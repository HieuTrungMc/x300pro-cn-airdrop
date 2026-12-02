package mosey.rxfix;

import android.app.Application;
import android.app.Instrumentation;
import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.callbacks.XC_LoadPackage;
import java.io.InputStream;
import java.lang.reflect.Field;

/**
 * Mosey 60715's cpio reader (bua extends bub) only overrides single-byte read(), so
 * InputStream.read(byte[],int,int) feeds the gzip inflater and the progress callback one byte at a
 * time (~0.7 MB/s). Delegate bulk reads to the stream bub wraps; bub.read() already forwards to it.
 */
public final class Main implements IXposedHookLoadPackage {
    private static final String PKG = "com.google.android.mosey";
    private static final long VERSION = 60715L;
    private static boolean installed;

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam lp) throws Throwable {
        if (!PKG.equals(lp.packageName) || !PKG.equals(lp.processName)) return;
        final ClassLoader cl = lp.classLoader;
        XposedBridge.hookMethod(
                Instrumentation.class.getMethod("callApplicationOnCreate", Application.class),
                new XC_MethodHook() {
                    @Override
                    protected void beforeHookedMethod(MethodHookParam p) throws Throwable {
                        if (installed) return;
                        installed = true;
                        Application app = (Application) p.args[0];
                        long v = app.getPackageManager().getPackageInfo(PKG, 0).getLongVersionCode();
                        if (v != VERSION) {
                            XposedBridge.log("mosey-rxfix: Mosey " + v + " is not " + VERSION + "; inactive");
                            return;
                        }
                        try {
                            install(cl);
                        } catch (Throwable t) {
                            XposedBridge.log("mosey-rxfix: classes do not match, inactive: " + t);
                        }
                    }
                });
    }

    private static void install(ClassLoader cl) throws Throwable {
        final Class<?> bua = Class.forName("bua", false, cl);
        Class<?> bub = Class.forName("bub", false, cl);
        if (bua.getSuperclass() != bub || bub.getSuperclass() != InputStream.class) {
            throw new IllegalStateException("bua/bub hierarchy changed");
        }
        final Field inner = bub.getDeclaredField("a");
        if (inner.getType() != InputStream.class) throw new IllegalStateException("bub.a type changed");
        inner.setAccessible(true);
        try {
            bua.getDeclaredMethod("read", byte[].class, int.class, int.class);
            throw new IllegalStateException("bua already has a bulk read");
        } catch (NoSuchMethodException expected) {
            // the bug this module fixes
        }
        XposedBridge.hookMethod(
                InputStream.class.getDeclaredMethod("read", byte[].class, int.class, int.class),
                new XC_MethodHook() {
                    @Override
                    protected void beforeHookedMethod(MethodHookParam p) {
                        // Offset 0 only: the inner reader's CRC loop indexes the buffer from 0.
                        if (p.thisObject == null || p.thisObject.getClass() != bua || (Integer) p.args[1] != 0) return;
                        try {
                            InputStream in = (InputStream) inner.get(p.thisObject);
                            p.setResult(in.read((byte[]) p.args[0], 0, (Integer) p.args[2]));
                        } catch (Throwable t) {
                            p.setThrowable(t);
                        }
                    }
                });
        XposedBridge.log("mosey-rxfix: bulk cpio reads active");
    }
}
