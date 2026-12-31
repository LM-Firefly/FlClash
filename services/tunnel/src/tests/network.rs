use crate::network::{outside, resolvers, Link, Physical, Reported, Update};

#[test]
fn only_what_changed_is_told() {
    let mut reported = Reported::new(vec!["a".into()], Some(1), Link::default());
    let told = |dns: Option<&str>, interface_changed| {
        let dns_servers = dns.map(|dns| match dns {
            "" => Vec::new(),
            dns => vec![dns.into()],
        });
        Some(Update {
            dns_servers,
            interface_changed,
            link: Link::default(),
        })
    };

    let dns = |dns: &str| Some(vec![dns.into()]);

    let mut next = |dns, id| reported.next(dns, id, Link::default());

    assert_eq!(next(dns("a"), Some(1)), None);
    assert_eq!(next(dns("b"), Some(1)), told(Some("b"), false));
    assert_eq!(next(Some(Vec::new()), None), told(Some(""), false));
    assert_eq!(next(dns("b"), Some(2)), told(Some("b"), true));
    assert_eq!(next(None, Some(2)), None);
    assert_eq!(next(dns("b"), Some(2)), None);
}

#[test]
fn each_new_interface_is_told_once_and_as_empty_while_there_is_none() {
    let mut reported = Reported::new(vec![], None, Link::default());
    let mut told = |id, name: &str| {
        let update = reported.next(
            None,
            id,
            Link {
                default_interface: Some(name.into()),
                gateway: None,
            },
        )?;
        Some((update.link.default_interface?, update.interface_changed))
    };

    for (id, name, interface_changed) in [
        (Some(1), "wlan0", false),
        (None, "", false),
        (Some(1), "wlan0", true),
        (Some(1), "wlan1", false),
        (Some(2), "rmnet0", true),
    ] {
        assert_eq!(told(id, name), Some((name.into(), interface_changed)));
        assert_eq!(told(id, name), None);
    }
}

#[test]
fn a_network_after_a_loss_is_one_change_though_it_is_the_same() {
    let mut reported = Reported::new(vec!["a".into()], Some(1), Link::default());
    let mut changes = |ids: &[Option<i64>]| {
        let told = ids
            .iter()
            .filter_map(|id| reported.next(None, *id, Link::default()));
        told.filter(|update| update.interface_changed).count()
    };

    assert_eq!(changes(&[None, None]), 0);
    assert_eq!(changes(&[Some(1)]), 1);
    assert_eq!(changes(&[Some(1), Some(1)]), 0);
    assert_eq!(changes(&[None, Some(2), Some(2)]), 1);
}

#[test]
fn the_first_network_a_run_learns_of_is_no_change() {
    for known in [vec![], vec!["a".into()]] {
        let mut reported = Reported::new(known, None, Link::default());
        for id in [None, Some(1)] {
            assert_eq!(reported.next(None, id, Link::default()), None);
        }
    }
}

#[test]
fn the_tunnels_own_resolvers_say_nothing_of_the_network() {
    let tunnel = ["172.19.0.2".into(), "fdfe::2".into()];
    let own = ["172.19.0.2:53".into(), "[fdfe::2]:53".into()];

    assert_eq!(outside(own.to_vec(), &tunnel), None);
    let with_another = [&own[..], &["10.0.0.1:53".into()]].concat();
    let left = Some(vec!["10.0.0.1:53".into()]);
    assert_eq!(outside(with_another, &tunnel), left);
}

#[test]
fn only_resolvers_a_socket_outside_the_tunnel_reaches_are_given() {
    let tunnel = ["198.18.0.2".into(), "fdfe:dcba:9876::2".into()];
    let given = |interface: Option<&str>, dns: &[&str]| {
        let physical = Physical {
            id: None,
            kind: None,
            interface: interface.map(Into::into),
            dns: dns.iter().map(|dns| (*dns).into()).collect(),
            gateways: vec![],
        };
        let index_of = |name: &str| (name == "wlan0").then_some(7);
        resolvers(&physical, &tunnel, index_of)
    };
    let mixed = ["fe80::1", "192.168.1.1", "2001:db8::1"];
    let others = ["192.168.1.1:53", "[2001:db8::1]:53"];

    let linked = ["[fe80::1%7]:53", others[0], others[1]];
    assert_eq!(given(Some("wlan0"), &mixed), linked);
    assert_eq!(given(Some("gone0"), &mixed), others);
    assert_eq!(given(None, &mixed), others);
    let own_zone = ["fe80::1%3", "fe80::1%wlan0", "fe80::1%0"];
    let zoned = ["[fe80::1%3]:53", "[fe80::1%7]:53"];
    assert_eq!(given(Some("gone0"), &own_zone), zoned);

    let twice = ["192.168.1.1", "::ffff:192.168.1.1", "192.168.1.1"];
    assert_eq!(given(None, &twice), [others[0]]);
    for unusable in [
        "127.0.0.1",
        "::1",
        "0.0.0.0",
        "::",
        "224.0.0.251",
        "ff02::fb",
        "198.18.0.2",
        "fdfe:dcba:9876::2",
        "::ffff:127.0.0.1",
        "::ffff:198.18.0.2",
        "",
    ] {
        assert!(given(Some("wlan0"), &[unusable]).is_empty(), "{unusable}");
    }
}

#[test]
fn the_gateway_is_the_first_real_ipv4_router_and_is_told_once() {
    let link = |gateways: &[&str]| {
        Link::of(Some(&Physical {
            id: Some(1),
            kind: None,
            interface: Some("wlan0".into()),
            dns: vec![],
            gateways: gateways.iter().map(|each| (*each).into()).collect(),
        }))
    };
    let mut reported = Reported::new(vec![], Some(1), link(&["192.168.1.1"]));
    let mut told = |link| reported.next(None, Some(1), link)?.link.gateway;

    assert_eq!(told(link(&["192.168.1.1"])), None);
    let mixed = ["fe80::1", "0.0.0.0", "10.0.0.1", "10.0.0.2"];
    assert_eq!(told(link(&mixed)).as_deref(), Some("10.0.0.1"));
    assert_eq!(told(link(&mixed)), None);
    for none in [&["fe80::1"][..], &["0.0.0.0"], &[]] {
        assert_eq!(told(link(none)).as_deref(), Some(""), "{none:?}");
        assert_eq!(told(link(&mixed)).as_deref(), Some("10.0.0.1"));
    }
    assert_eq!(told(Link::of(None)).as_deref(), Some(""));
}
