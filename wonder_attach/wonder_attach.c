// SPDX-License-Identifier: GPL-2.0
#define pr_fmt(fmt) "wonder_attach: " fmt
#include <linux/completion.h>
#include <linux/delay.h>
#include <linux/module.h>
#include <linux/netdevice.h>
#include <linux/of.h>
#include <linux/of_platform.h>
#include <linux/platform_device.h>
#include <linux/rtnetlink.h>
#include <linux/slab.h>
#include <net/cfg80211.h>
#include <net/net_namespace.h>

#if !defined(CONFIG_OF_KOBJ) || defined(CONFIG_OF_DYNAMIC) || \
    !defined(CONFIG_STACKTRACE_BUILD_ID) || !defined(CONFIG_MODULE_UNLOAD)
#error "This attachment is for the static OF tree and module ABI of PD2502 OS7"
#endif
static_assert(sizeof(struct module) == 1600);
static_assert(offsetof(struct module, init) == 392);
static_assert(offsetof(struct module, exit) == 1528);
static_assert(sizeof(struct platform_device) == 1008);
static_assert(offsetof(struct platform_device, dev) == 16);
static_assert(offsetof(struct device, of_node) == 744);
static_assert(offsetof(struct device, driver_data) == 152);
static_assert(sizeof(struct device_node) == 248);

static char *provider_node;
module_param(provider_node, charp, 0444);
MODULE_PARM_DESC(provider_node, "Absolute path of an unused phandled leaf below / or /soc");

/* Build IDs of vivo's two radio drivers. Default is firmware 17.1.13.6; -DFW_13_12 is 17.1.13.12
 * (tools/attach_13_12.py makes that file by swapping these bytes in the 13.6 build).
 */
#ifdef FW_13_12
#define MTK_BUILD_ID { 0x49,0x9e,0xdb,0x4e,0x7d,0xde,0x49,0x6c,0x12,0xa1, \
		       0xfb,0x3f,0x33,0xcd,0x87,0x31,0xd8,0x7f,0xe7,0x0b }
#define WONDER_BUILD_ID { 0xf4,0x17,0x0f,0x4f,0xa8,0x9e,0x19,0xaa,0x50,0x6e, \
			  0x19,0xa8,0xce,0x2c,0x5c,0xe6,0xab,0x30,0x79,0x2f }
#else
#define MTK_BUILD_ID { 0x83,0x8a,0x32,0x64,0x39,0x0c,0x67,0xe8,0xb7,0x4b, \
		       0xbe,0x82,0x52,0x46,0x6c,0xc8,0xd4,0xc2,0x5f,0x7f }
#define WONDER_BUILD_ID { 0x59,0x17,0xe1,0x4c,0x58,0x24,0x9c,0x26,0xee,0xdb, \
			  0x02,0xac,0x33,0x57,0xa8,0x3a,0x1e,0x2d,0xc2,0x30 }
#endif

/* Embedded devices have an explicit final-release fence for module storage. */
struct endpoint {
	struct platform_device pdev;
	struct completion released;
	const char *driver_name;
	const char *module_name;
	u8 build_id[20];
	struct module *owner;
	bool added;
};

static void endpoint_release(struct device *dev)
{
	struct platform_device *pdev = to_platform_device(dev);
	struct endpoint *ep = container_of(pdev, struct endpoint, pdev);

	kfree(pdev->driver_override);
	of_node_put(dev->of_node);
	complete(&ep->released);
}

static struct endpoint provider = {
	.pdev = { .name = "vendor_wonder_dev", .id = PLATFORM_DEVID_NONE,
		  .dev = { .release = endpoint_release, .of_node_reused = true } },
	.driver_name = "vendor_wonder_dev",
	.module_name = "wlan_drv_gen4m_6993_6653",
	.build_id = MTK_BUILD_ID,
};

static struct endpoint consumer = {
	.pdev = { .name = "wonder-device", .id = PLATFORM_DEVID_NONE,
		  .dev = { .release = endpoint_release } },
	.driver_name = "wonder",
	.module_name = "wonder",
	.build_id = WONDER_BUILD_ID,
};

static __be32 provider_cell;
static struct property provider_ref = {
	.name = "wondertap-provider", .length = sizeof(provider_cell), .value = &provider_cell,
};
static struct property okay = {
	.name = "status", .length = sizeof("okay"), .value = "okay", .next = &provider_ref,
};
static struct property compatible = {
	.name = "compatible", .length = sizeof("google,wonder-drv-v1"),
	.value = "google,wonder-drv-v1", .next = &okay,
};
static struct device_node wonder_node = {
	.name = "wonder-device", .full_name = "wonder-device", .properties = &compatible,
};
static DECLARE_COMPLETION(node_released);
static bool node_added;

static void node_release(struct kobject *obj)
{
	complete(&node_released);
}

static const struct kobj_type node_type = { .release = node_release };

static int check_singleton(struct device *dev, void *unused)
{
	const struct device_driver *drv;
	bool busy;

	device_lock(dev);
	drv = dev->driver;
	busy = drv && (!strcmp(drv->name, provider.driver_name) ||
		       !strcmp(drv->name, consumer.driver_name));
	device_unlock(dev);
	if (busy)
		pr_err("existing stock binding at %s\n", dev_name(dev));
	return busy ? -EBUSY : 0;
}

/* Reject any aligned word equal to the handle outside handle declarations.
 * This conservative read-only scan can reject coincidental integer matches.
 * Tree nodes are permanent in this configuration. Use OF traversal helpers.
 */
static bool referenced_elsewhere(phandle wanted)
{
	struct device_node *np = of_root;

	while (np) {
		struct device_node *next;
		struct property *pp;

		for_each_property_of_node(np, pp) {
			int pos;

			if (!strcmp(pp->name, "phandle") || !strcmp(pp->name, "linux,phandle"))
				continue;
			for (pos = 0; pos <= pp->length - (int)sizeof(__be32); pos += 4) {
				__be32 word;

				memcpy(&word, (u8 *)pp->value + pos, sizeof(word));
				if (be32_to_cpu(word) == wanted) {
					pr_err("phandle value also occurs in %pOF/%s\n", np, pp->name);
					return true;
				}
			}
		}
		next = of_get_next_child(np, NULL);
		while (!next && np->parent) {
			struct device_node *parent = np->parent;

			next = of_get_next_child(parent, np);
			np = parent;
		}
		np = next;
	}
	return false;
}

static int validate_donor(struct device_node *np)
{
	struct platform_device *claimed;
	struct device_node *resolved;
	struct device_node *soc;
	struct property *pp;
	u32 value;

	if (!np || !np->parent || np->child ||
	    of_node_check_flag(np, OF_DETACHED) || of_node_check_flag(np, OF_POPULATED) ||
	    READ_ONCE(np->fwnode.dev) || !of_device_is_available(np))
		return -ENODEV;
	if (np->parent != of_root) {
		soc = of_find_node_by_path("/soc");
		if (np->parent != soc || !of_device_is_compatible(soc, "simple-bus")) {
			of_node_put(soc);
			return -EINVAL;
		}
		of_node_put(soc);
	}
	if (of_property_read_u32(np, "phandle", &value) ||
	    !value || value == U32_MAX || value != np->phandle)
		return -EINVAL;
	for_each_property_of_node(np, pp) {
		if (strcmp(pp->name, "name") && strcmp(pp->name, "status") &&
		    strcmp(pp->name, "phandle") && strcmp(pp->name, "linux,phandle")) {
			pr_err("%pOF has a functional property: %s\n", np, pp->name);
			return -EINVAL;
		}
	}
	resolved = of_find_node_by_phandle(value);
	of_node_put(resolved);
	if (resolved != np)
		return -EINVAL;
	claimed = of_find_device_by_node(np);
	if (claimed) {
		put_device(&claimed->dev);
		return -EBUSY;
	}
	return referenced_elsewhere(value) ? -EBUSY : 0;
}

static int add_endpoint(struct endpoint *ep, struct device_node *np)
{
	struct device *dev = &ep->pdev.dev;
	int ret, attempt;

	init_completion(&ep->released);
	/* A borrowed identity must not become the live fwnode's owning device. */
	dev->of_node = of_node_get(np);
	pr_info("register %s\n", ep->pdev.name);
	ret = platform_device_register(&ep->pdev);
	if (ret) {
		platform_device_put(&ep->pdev);
		wait_for_completion(&ep->released);
		return ret;
	}
	ep->added = true;
	/* device_add success does not imply probe success. Never repeat a probe. */
	for (attempt = 0; attempt < 40; attempt++) {
		const struct device_driver *drv;

		device_lock(dev);
		drv = dev->driver;
		if (drv) {
			struct module *owner = drv->owner;

			ret = -ESTALE;
			if (owner && !strcmp(drv->name, ep->driver_name) &&
			    !strcmp(module_name(owner), ep->module_name) &&
			    !memcmp(owner->build_id, ep->build_id, sizeof(ep->build_id)) &&
			    try_module_get(owner)) {
				ep->owner = owner;
				ret = 0;
			}
			device_unlock(dev);
			if (!ret)
				pr_info("bound %s -> %s (%s)\n", ep->pdev.name,
					ep->driver_name, ep->module_name);
			return ret;
		}
		device_unlock(dev);
		msleep(50);
	}
	pr_err("%s has no bound driver\n", ep->pdev.name);
	return -ENODEV;
}

static void drop_endpoint(struct endpoint *ep)
{
	if (!ep->added)
		return;
	pr_info("unregister %s\n", ep->pdev.name);
	platform_device_unregister(&ep->pdev);
	wait_for_completion(&ep->released);
	ep->added = false;
	module_put(ep->owner);
	ep->owner = NULL;
}

/* Close live Wonder VIFs before stock remove disconnects the provider ops.
 * The vendor-command array belongs to wonder.ko. A lower MTK netdev or an
 * unrelated interface called wonder0 cannot pass this ownership test.
 */
static void close_wonder_vifs(void)
{
	struct net_device *dev;

	if (!consumer.owner)
		return;
	rtnl_lock();
	for_each_netdev(&init_net, dev) {
		struct wireless_dev *wdev = dev->ieee80211_ptr;

		if (wdev && netif_running(dev) &&
		    within_module((unsigned long)wdev->wiphy->vendor_commands, consumer.owner)) {
			pr_info("closing %s before component unbind\n", dev->name);
			dev_close(dev);
		}
	}
	rtnl_unlock();
}

static void detach(void)
{
	close_wonder_vifs();
	drop_endpoint(&consumer);
	if (node_added) {
		kobject_del(&wonder_node.kobj);
		kobject_put(&wonder_node.kobj);
		wait_for_completion(&node_released);
		node_added = false;
	}
	drop_endpoint(&provider);
	pr_info("attachment removed\n");
}

static int __init attach_init(void)
{
	struct platform_device *found;
	struct device_node *np, *target;
	bool handed_over;
	int ret;

	if (!provider_node || *provider_node != '/' || !provider_node[1] ||
	    strchr(provider_node, ':')) {
		pr_err("supply provider_node=<absolute-unused-leaf-path>\n");
		return -EINVAL;
	}
	np = of_find_node_by_path(provider_node);
	ret = validate_donor(np);
	if (ret) {
		pr_err("donor %s rejected (%d)\n", provider_node, ret);
		goto out;
	}
	ret = bus_for_each_dev(&platform_bus_type, NULL, NULL, check_singleton);
	if (ret)
		goto out;
	pr_info("donor %pOF phandle=%#x\n", np, np->phandle);
	ret = add_endpoint(&provider, np);
	if (ret)
		goto rollback;

	provider_cell = cpu_to_be32(np->phandle);
	fwnode_init(&wonder_node.fwnode, &of_fwnode_ops);
	of_node_set_flag(&wonder_node, OF_DETACHED);
	/* Publish a private sysfs target, outside the firmware tree. */
	ret = kobject_init_and_add(&wonder_node.kobj, &node_type, &provider.pdev.dev.kobj,
				   "r41-wonder-node");
	if (ret) {
		kobject_put(&wonder_node.kobj);
		wait_for_completion(&node_released);
		goto rollback;
	}
	node_added = true;
	target = of_parse_phandle(&wonder_node, "wondertap-provider", 0);
	found = target ? of_find_device_by_node(target) : NULL;
	ret = target == np && found == &provider.pdev ? 0 : -ENODEV;
	if (found)
		put_device(&found->dev);
	of_node_put(target);
	if (ret)
		goto rollback;
	pr_info("provider phandle and platform lookup verified\n");
	ret = add_endpoint(&consumer, &wonder_node);
	if (ret)
		goto rollback;

	/* MTK probe ignores component_add's result. A successful master bind
	 * is what first populates the provider's driver_data on these bytes.
	 */
	device_lock(&provider.pdev.dev);
	handed_over = provider.pdev.dev.driver && platform_get_drvdata(&provider.pdev);
	device_unlock(&provider.pdev.dev);
	if (!handed_over) {
		pr_err("stock master did not receive the provider\n");
		ret = -ENOLINK;
		goto rollback;
	}
	pr_info("stock component handoff verified\n");
	goto out;
rollback:
	pr_err("attachment failed (%d), unwinding\n", ret);
	detach();
out:
	of_node_put(np);
	return ret;
}

module_init(attach_init);
module_exit(detach);
MODULE_DESCRIPTION("PD2502 OS7 stock Wonder platform-device attachment");
MODULE_LICENSE("GPL");

