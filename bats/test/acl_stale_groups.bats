#!/usr/bin/env bats

# ACL evaluation must use the union of the process' session groups and the current NSS
# memberships of the calling user (user::getAclGroupList, nanochonk finding 2).  A deny
# entry for a group that is present in the group database but absent from a stale or
# reduced session token must not be bypassed.
#
# These tests need root: only root may call setgroups(), which is how the tests forge a
# session token that deliberately omits one of the user's NSS groups.

setup() {
    load 'test_helper/common-setup'
    _common_setup

    target=nobody
    conf=/tmp/ws_acl_stale.conf
    # guard flag: only the sudo-tagged tests on a capable host need the group fixtures
    acl_groups_ready=0
}

teardown() {
    if [ "$acl_groups_ready" = "1" ]; then
        gpasswd -d "$target" wsaclgrant >/dev/null 2>&1 || true
        gpasswd -d "$target" wsacldeny >/dev/null 2>&1 || true
        groupdel wsaclgrant >/dev/null 2>&1 || true
        groupdel wsacldeny >/dev/null 2>&1 || true
    fi
    rm -rf "/tmp/ws/ws1/${target}-ACLSTALE" "/tmp/ws/ws1-db/${target}-ACLSTALE" "$conf"
}

# stale-token config: ws1 is granted through +wsaclgrant and denied through -wsacldeny;
# dbuid/dbgid use the target's own ids to stay valid (and the ACL gate is reached long
# before any database access)
stale_conf() {
    cat > "$conf" <<EOF
admins: [root]
adminmail: [root@a.com]
clustername: bats
dbgid: $(id -g "$target")
dbuid: $(id -u "$target")
duration: 10
maxextensions: 3
smtphost: localhost
mail_from: root@localhost
default: ws1
workspaces:
  ws1:
    database: /tmp/ws/ws1-db
    deleted: .removed
    group_acl: ["+wsaclgrant", "-wsacldeny"]
    keeptime: 7
    spaces: [/tmp/ws/ws1]
EOF
}

# bats test_tags=sudo
@test "ws_allocate: deny for an NSS-only group is not bypassed by a stale session token" {
    if [ "$EUID" -ne 0 ]; then
        skip "Needs to be run as root"
    fi
    for tool in setpriv gpasswd groupadd groupdel; do
        command -v "$tool" >/dev/null 2>&1 || skip "missing $tool"
    done

    groupadd wsaclgrant
    groupadd wsacldeny
    gpasswd -a "$target" wsaclgrant >/dev/null
    gpasswd -a "$target" wsacldeny >/dev/null
    acl_groups_ready=1

    # sanity: NSS must really know both memberships, and the target's primary group must
    # not collide with either ACL group (then the forged token would prove nothing)
    id -nG "$target" | grep -qw wsaclgrant
    id -nG "$target" | grep -qw wsacldeny
    [ "$(id -gn "$target")" != wsaclgrant ] && [ "$(id -gn "$target")" != wsacldeny ]

    stale_conf
    # forge the stale session: the supplementary group list holds wsaclgrant (so the grant
    # is visible) but not wsacldeny (the deny would be invisible to a session-only group
    # list, exactly like a membership added to NSS after the login token was created)
    run setpriv --reuid "$target" --regid "$(id -gn "$target")" --groups wsaclgrant \
        ws_allocate --config "$conf" ACLSTALE 5

    # the NSS-union group list must apply the -wsacldeny deny and leave no usable fs
    assert_failure
    assert_output --partial "no valid filesystems in configuration"
}
