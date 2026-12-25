setup() {
    load 'test_helper/common-setup'
    _common_setup
    ws_name="bats_workspace_test"
    export ws_name
}

@test "ws_allocate present" {
    which ws_allocate
}

@test "ws_allocate print version" {
    run ws_allocate --version
    assert_output --partial "ws_allocate"
    assert_success
}

@test "ws_allocate print help" {
    run ws_allocate --help
    assert_output --partial "Usage"
    assert_success
}

@test "ws_allocate creates directory" {
    wsdir=$(ws_allocate --config bats/ws.conf $ws_name)
    assert_dir_exists $wsdir
}

@test "ws_allocate stores exact owner in DB entry" {
    ws_allocate --config bats/ws.conf $ws_name >/dev/null
    dbentry="/tmp/ws/ws2-db/${USER}-${ws_name}"
    assert_file_exists "$dbentry"
    run cat "$dbentry"
    # the `user` field records the owner explicitly, so tools must not guess
    # it from the (ambiguous) username-workspacename id anymore
    assert_output --partial "user: ${USER}"
    rm -f "$dbentry"
}

@test "ws_allocate rejects dangerous workspace names" {
    # prevent trying to level up directories
    run ws_allocate --config bats/ws.conf '../noup'
    assert_failure
    run ws_allocate --config bats/ws.conf 'no/../up'
    assert_failure
    run ws_allocate --config bats/ws.conf 'noup/..'
    assert_failure

    # forbid slashes in names, e.g., potential risk for absolute paths
    run ws_allocate --config bats/ws.conf 'no/slashes'
    assert_failure

    # forbid snake in names, e.g., potential risk for home path access
    run ws_allocate --config bats/ws.conf 'no~home'
    assert_failure

    # prevent any malicious command injections in bash scripts
    run ws_allocate --config bats/ws.conf 'no;semicolons'
    assert_failure
    run ws_allocate --config bats/ws.conf 'no`semicolons'
    assert_failure
    run ws_allocate --config bats/ws.conf 'no#comments'
    assert_failure
    run ws_allocate --config bats/ws.conf 'no$dollars'
    assert_failure

    # potentially dangerous as well in bash scripts, e.g., globbing
    run ws_allocate --config bats/ws.conf 'no?questions'
    assert_failure
    run ws_allocate --config bats/ws.conf 'no*stars'
    assert_failure
    run ws_allocate --config bats/ws.conf 'no:colons'
    assert_failure
    run ws_allocate --config bats/ws.conf 'no,commas'
    assert_failure

    # other things we do not want in workspace names
    run ws_allocate --config bats/ws.conf '_StartingWithUnderscoreDisallowed'
    assert_failure
}

@test "ws_allocate warn about missing adminmail in config" {
    run ws_allocate --config bats/bad_ws.conf TEST
    assert_output  --partial "warning: No adminmail in config!"
    assert_success
}

@test "ws_allocate bad config, no workspaces" {
    run ws_allocate --config bats/no_ws_ws.conf TEST
    assert_output  --partial "no valid filesystems"
    assert_failure
}

@test "ws_allocate not alloctable" {
    run ws_allocate --config bats/permissions_ws.conf -F ws1 TEST
    assert_output  --partial "not be used for allocation"
    assert_failure
}

@test "ws_allocate not extendable" {
    run ws_allocate --config bats/ws.conf -F ws1 TEST_EXTEND 4
    assert_success
    run ws_allocate --config bats/permissions_ws.conf -F ws1 -x TEST_EXTEND 8
    assert_output  --partial "can not be extended"
    assert_failure
}


@test "ws_allocate bad option" {
    run ws_allocate --config bats/bad_ws.conf --doesnotexist WS
    assert_output  --partial "Usage"
    assert_failure
}

@test "ws_allocate no option" {
    run ws_allocate --config bats/bad_ws.conf
    assert_output  --partial "Usage"
    assert_failure
}

@test "ws_allocate invalid name" {
    run ws_allocate --config bats/ws.conf INVALID/NAME
    assert_output  --partial "Illegal workspace name"
    assert_failure
}

@test "ws_allocate too long duration (allocation and extension)" {
    run ws_allocate --config bats/ws.conf TOLONG 1000
    assert_output  --partial "duration longer than allowed"
    assert_success
    run ws_allocate --config bats/ws.conf --yes -x TOLONG 1000
    assert_success
    assert_output  --partial "duration longer than allowed"
    rm -f /tmp/ws/ws2-db/${USER}-TOLONG
}

@test "ws_allocate without duration" {
    [ -f ~/.ws_user.conf ] && mv -f ~/.ws_user.conf ~/.ws_user.conf_testbackup
    run ws_allocate --config bats/ws.conf NODURATION
    assert_success
    assert_output --partial "remaining time in days: 30"
    [ -f ~/.ws_user.conf_testbackup ] && mv -f ~/.ws_user.conf_testbackup ~/.ws_user.conf
    rm -f /tmp/ws/ws2-db/${USER}-NODURATION
}

@test "ws_allocate with duration" {
    run ws_allocate --config bats/ws.conf DURATION 7
    assert_success
    assert_output --partial "remaining time in days: 7"
    rm -f /tmp/ws/ws2-db/${USER}-DURATION
}

@test "ws_allocate with reminder, no email" {
    [ -f ~/.ws_user.conf ] && mv -f ~/.ws_user.conf ~/.ws_user.conf_testbackup
    run ws_allocate --config bats/ws.conf -r 7 REMINDER 10
    assert_output --partial "reminder email will be sent to local user account"
    assert_success
    rm -f ~/.ws_user.conf
    [ -f ~/.ws_user.conf_testbackup ] && mv -f ~/.ws_user.conf_testbackup ~/.ws_user.conf
    rm -f /tmp/ws/ws2-db/${USER}-REMINDER
}

@test "ws_allocate with reminder, invalid email" {
    run ws_allocate --config bats/ws.conf -r 1 -m a@b REMINDER
    assert_output --partial "Invalid email address"
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-REMINDER
}

@test "ws_allocate with reminder, valid email" {
    run ws_allocate --config bats/ws.conf -r 1 -m a@b.c REMINDER 10
    assert_output --partial "remaining time in days: 10"
    assert_success
    run ws_list --config bats/ws.conf -v REMINDER
    assert_output --partial "a@b.c"
    rm -f /tmp/ws/ws2-db/${USER}-REMINDER
}

@test "ws_allocate with reminder, mail without @ falls back to local account" {
    # L7 regression: '@'-less -m values used to skip validation and were stored raw,
    # so every reminder of the entry's lifetime silently failed against the typo
    run ws_allocate --config bats/ws.conf -r 1 -m user-at-example.com NOATSIGN 10
    assert_output --partial "Invalid email address"
    assert_success
    run ws_list --config bats/ws.conf -v NOATSIGN
    # the stored mail address must be the local fallback, not the typo
    refute_output --partial "user-at-example.com"
    rm -f /tmp/ws/ws2-db/${USER}-NOATSIGN
}

@test "ws_allocate accepts own bare username as local mail address" {
    # the local-account fallback is exactly the bare username; passing it explicitly
    # must not trigger the validator
    run ws_allocate --config bats/ws.conf -r 1 -m $USER BARESELF 10
    refute_output --partial "Invalid email address"
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-BARESELF
}

@test "ws_allocate with user config for email and duration" {
    [ -f ~/.ws_user.conf ] && mv -f ~/.ws_user.conf ~/.ws_user.conf_testbackup
    echo "mail: mail@valid.domain" > ~/.ws_user.conf
    echo "duration: 14" >> ~/.ws_user.conf
    run ws_allocate --config bats/ws.conf -r 1 REMINDER
    assert_output --partial "Took email address"
    assert_output --partial "remaining time in days: 14"
    assert_success
    rm -f ~/.ws_user.conf
    [ -f ~/.ws_user.conf_testbackup ] && mv -f ~/.ws_user.conf_testbackup ~/.ws_user.conf
    rm -f /tmp/ws/ws2-db/${USER}-REMINDER
}

@test "ws_allocate survives malformed user config by using defaults" {
    # SECREVIEW L9 regression: a wrong type in ~/.ws_user.conf used to abort
    # ws_allocate with an uncaught YAML exception instead of falling back to defaults
    [ -f ~/.ws_user.conf ] && mv -f ~/.ws_user.conf ~/.ws_user.conf_testbackup
    echo "mail: mail@valid.domain" > ~/.ws_user.conf
    echo "duration: 1w" >> ~/.ws_user.conf
    run ws_allocate --config bats/ws.conf -r 1 BADUCONF
    assert_success
    assert_output --partial "could not parse ~/.ws_user.conf"
    refute_output --partial "Took email address"
    refute_output --partial "remaining time in days: 14"
    rm -f ~/.ws_user.conf
    [ -f ~/.ws_user.conf_testbackup ] && mv -f ~/.ws_user.conf_testbackup ~/.ws_user.conf
    rm -f /tmp/ws/ws2-db/${USER}-BADUCONF
}

@test "ws_allocate with filesystem" {
    run ws_allocate --config bats/ws.conf -F ws1 WS1 10
    assert_success
    run ws_list --config bats/ws.conf -F ws1 WS1
    assert_output --partial "filesystem name      : ws1"
    rm -f /tmp/ws/ws1-db/${USER}-WS1
}

@test "ws_allocate with bad filesystem" {
    run ws_allocate --config bats/ws.conf -F wsX WS1 10
    assert_failure
    assert_output --partial "not allowed"
}

@test "ws_allocate with comment" {
    run ws_allocate --config bats/ws.conf -c "this is a comment" WS2 10
    assert_success
    run ws_list --config bats/ws.conf  WS2
    assert_output --partial "this is a comment"
    rm -f /tmp/ws/ws2-db/${USER}-WS2
}

@test "ws_allocate with group" {
    run ws_allocate --config bats/ws.conf -g -- WS2 10
    assert_success
    wsdir=$(ws_find --config bats/ws.conf WS2)
    run stat $wsdir
    assert_output --partial "drwxr-s---"
    rm -f /tmp/ws/ws2-db/${USER}-WS2
}

@test "ws_allocate with invalid group" {
    run ws_allocate --config bats/ws.conf -G INVALID_GROUP WS2 10
    assert_output --partial "invalid group specified!"
    assert_failure
}

@test "ws_allocate -x with correct group but bad workspace" {
    run ws_allocate --config bats/ws.conf -u userb -x DOES_NOT_EXIST 20
    assert_failure
    assert_output --partial "can not be extended"
}

@test "ws_allocate with -x, invalid extension, too many extensions, changing comment" {
    ws_name=extensiontest-$RANDOM
    run ws_allocate --config bats/ws.conf -x DOES_NOT_EXIST 10
    assert_failure
    assert_output --partial "workspace does not exist, can not be extended!"

    run ws_allocate --config bats/ws.conf "$ws_name" 10
    assert_success
    assert_output --partial "remaining time in days: 10"

    run ws_allocate --yes --config bats/ws.conf -x "$ws_name" 20
    assert_success
    assert_output --partial "extending workspace"
    assert_output --partial "remaining extensions  : 2"
    assert_output --partial "remaining time in days: 20"

    run ws_allocate --yes --config bats/ws.conf -c "add a comment" -x "$ws_name" 1
    assert_success
    assert_output --partial "changed comment"
    assert_output --partial "remaining extensions  : 2"
    # FIXME: is 2 correct here??

    run ws_allocate --yes --config bats/ws.conf -x "$ws_name" 5
    assert_success
    assert_output --partial "remaining extensions  : 1"

    run ws_allocate --yes --config bats/ws.conf -x "$ws_name" 10
    assert_success
    assert_output --partial "remaining extensions  : 0"

    run ws_allocate --yes --config bats/ws.conf -x "$ws_name" 15
    assert_failure
    assert_output --partial "no more extensions!"

    rm -f /tmp/ws/ws2-db/${USER}-$ws_name
}

@test "ws_allocate change comment (no extension)" {
    run ws_allocate --config bats/ws.conf -F ws1 TESTCOMMENT 10
    assert_success
    run ws_allocate --config bats/ws.conf -x -c "a comment" TESTCOMMENT
    assert_output --partial "changed comment"
    assert_output --partial "remaining extensions  : 3"
    run ws_list --config bats/ws.conf TESTCOMMENT
    assert_output --partial "a comment"
    ws_release --config bats/ws.conf TESTCOMMENT
}

@test "ws_allocate change mail (no extension)" {
    run ws_allocate --config bats/ws.conf -F ws1 TESTMAIL 10
    assert_success
    run ws_allocate --config bats/ws.conf -x -m "mymail@mail.com" TESTMAIL
    assert_output --partial "changed mail"
    assert_output --partial "remaining extensions  : 3"
    run ws_list --config bats/ws.conf -v TESTMAIL
    assert_output --partial "mymail"
    ws_release --config bats/ws.conf TESTMAIL
}

@test "ws_allocate -x with non-unique name" {
    ws_allocate --config bats/ws.conf -F ws1 TESTUNIQUE 10
    ws_allocate --config bats/ws.conf -F ws2 TESTUNIQUE 10
    run ws_allocate --config bats/ws.conf -x TESTUNIQUE 20
    assert_failure
    assert_output --partial "there is 2 workspaces"
    ws_release --config bats/ws.conf -F ws1 TESTUNIQUE
    ws_release --config bats/ws.conf -F ws2 TESTUNIQUE
}

@test "ws_allocate with user limit" {
    run ws_allocate --config bats/ws-with-userlimit.conf -F ws1 TESTLIMIT 1
    assert_failure
    assert_output --partial "too many workspaces"
}

@test "ws_allocate without user limit" {
    run ws_release --config bats/ws.conf -F ws1 TESTLIMIT >/dev/null 2>/dev/null
    run ws_allocate --config bats/ws.conf -F ws1 TESTLIMIT 1
    assert_success
    assert_output --partial "creating workspace"
}

@test "ws_allocate valid name with dashes" {
    run ws_allocate --config bats/ws.conf valid-name-test 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-valid-name-test
}

@test "ws_allocate valid name with underscores" {
    run ws_allocate --config bats/ws.conf valid_name_test 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-valid_name_test
}

@test "ws_allocate valid name with dots" {
    run ws_allocate --config bats/ws.conf valid.name.test 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-valid.name.test
}

@test "ws_allocate valid name single character" {
    run ws_allocate --config bats/ws.conf a 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-a
}

@test "ws_allocate valid name alphanumeric mix" {
    run ws_allocate --config bats/ws.conf Test123Mixed 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-Test123Mixed
}

@test "ws_allocate short form name option" {
    run ws_allocate --config bats/ws.conf -n shortname -d 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-shortname
}

@test "ws_allocate short form duration option" {
    run ws_allocate --config bats/ws.conf shortdur -d 7
    assert_success
    assert_output --partial "remaining time in days: 7"
    rm -f /tmp/ws/ws2-db/${USER}-shortdur
}

@test "ws_allocate short form filesystem option" {
    run ws_allocate --config bats/ws.conf -F ws1 shortfs 5
    assert_success
    rm -f /tmp/ws/ws1-db/${USER}-shortfs
}

@test "ws_allocate short form reminder option" {
    run ws_allocate --config bats/ws.conf -r 2 -m test@example.com shortrem 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-shortrem
}

@test "ws_allocate short form extension option" {
    ws_allocate --config bats/ws.conf shortext 5
    run ws_allocate --config bats/ws.conf -x shortext 10
    assert_success
    assert_output --partial "extending workspace"
    rm -f /tmp/ws/ws2-db/${USER}-shortext
}

@test "ws_allocate short form comment option" {
    run ws_allocate --config bats/ws.conf -c "short comment" shortcom 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-shortcom
}

@test "ws_allocate positional arguments" {
    run ws_allocate --config bats/ws.conf positional 14
    assert_success
    assert_output --partial "remaining time in days: 14"
    rm -f /tmp/ws/ws2-db/${USER}-positional
}

@test "ws_allocate workspace already exists" {
    ws_allocate --config bats/ws.conf EXISTS 5
    run ws_allocate --config bats/ws.conf EXISTS 10
    assert_output --partial "reusing workspace"
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-EXISTS
}

@test "ws_allocate extension with zero duration" {
    ws_allocate --config bats/ws.conf ZERODUR 10
    run ws_allocate --config bats/ws.conf -x -c "comment only" ZERODUR 0
    assert_success
    assert_output --partial "changed comment"
    rm -f /tmp/ws/ws2-db/${USER}-ZERODUR
}

@test "ws_allocate extension updates only comment" {
    ws_allocate --config bats/ws.conf ONLYCOM 10
    run ws_allocate --config bats/ws.conf -x -c "new comment" ONLYCOM
    assert_success
    assert_output --partial "changed comment"
    run ws_list --config bats/ws.conf ONLYCOM
    assert_output --partial "new comment"
    rm -f /tmp/ws/ws2-db/${USER}-ONLYCOM
}

@test "ws_allocate extension updates only mail" {
    ws_allocate --config bats/ws.conf ONLYMAIL 10
    run ws_allocate --config bats/ws.conf -x -m newemail@test.com ONLYMAIL
    assert_success
    assert_output --partial "changed mail"
    rm -f /tmp/ws/ws2-db/${USER}-ONLYMAIL
}

@test "ws_allocate extension updates comment and mail" {
    ws_allocate --config bats/ws.conf BOTH 10
    run ws_allocate --config bats/ws.conf -x -c "both" -m both@test.com BOTH
    assert_success
    assert_output --partial "changed comment"
    assert_output --partial "changed mail"
    rm -f /tmp/ws/ws2-db/${USER}-BOTH
}

@test "ws_allocate reminder warning when exceeds duration" {
    run ws_allocate --config bats/ws.conf -r 10 -m test@example.com REMWARN 5
    assert_output --partial "reminder email is sent after workspace expiry"
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-REMWARN
}

@test "ws_allocate with groupreadable creates correct permissions" {
    skip "requires specific group setup"
    ws_allocate --config bats/ws.conf -g testgroup GROUPREAD 5
    wsdir=$(ws_find --config bats/ws.conf GROUPREAD)
    run stat -c "%a" $wsdir
    # Should be 2750 or similar (readable by group)
    assert_output --regexp "27[0-5][0-9]"
    rm -f /tmp/ws/ws2-db/${USER}-GROUPREAD
}

@test "ws_allocate help message shows all options" {
    run ws_allocate --help
    assert_output --partial "duration"
    assert_output --partial "filesystem"
    assert_output --partial "reminder"
    assert_output --partial "mailaddress"
    assert_output --partial "extension"
    assert_output --partial "groupreadable"
    assert_output --partial "groupwritable"
    assert_output --partial "comment"
    assert_success
}

@test "ws_allocate config file option" {
    run ws_allocate --config bats/ws.conf conftest 5
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-conftest
}

@test "ws_allocate user config with group" {
    skip "requires user config setup"
    [ -f ~/.ws_user.conf ] && mv -f ~/.ws_user.conf ~/.ws_user.conf_testbackup
    echo "groupname: testgroup" > ~/.ws_user.conf
    run ws_allocate --config bats/ws.conf -g USERGROUP 5
    assert_output --partial "taking group"
    rm -f ~/.ws_user.conf
    [ -f ~/.ws_user.conf_testbackup ] && mv -f ~/.ws_user.conf_testbackup ~/.ws_user.conf
    rm -f /tmp/ws/ws2-db/${USER}-USERGROUP
}

@test "ws_allocate username option ignored for non-root" {
    run ws_allocate --config bats/ws.conf -u otheruser IGNOREUSR 5
    assert_output --partial "Ignoring username option"
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-IGNOREUSR
}

@test "ws_allocate creates db entry" {
    ws_allocate --config bats/ws.conf DBENTRY 5
    assert_file_exists /tmp/ws/ws2-db/${USER}-DBENTRY
    rm -f /tmp/ws/ws2-db/${USER}-DBENTRY
}

@test "ws_allocate output shows workspace path" {
    run ws_allocate --config bats/ws.conf SHOWPATH 5
    assert_output --regexp "/tmp/ws/ws2/.*SHOWPATH"
    assert_success
    rm -f /tmp/ws/ws2-db/${USER}-SHOWPATH
}

# regression tests for SECREVIEW L21: filesystem ACL validation in ws_allocate
# must use the calling user when no -u was given - an empty username matches no
# user_acl entry and used to deny every non-root allocation with -F on a
# filesystem that had any ACL configured
acl_conf() {
    conf=/tmp/ws_acl_allocate.conf
    cat > "$conf" <<EOF
admins: [root]
adminmail: [root@a.com]
clustername: bats
dbgid: 2
dbuid: 2
duration: 10
maxextensions: 3
smtphost: localhost
mail_from: root@localhost
default: ws2
workspaces:
  ws1:
    database: /tmp/ws/ws1-db
    deleted: .removed
    user_acl: [wsoutsider]
    keeptime: 7
    spaces: [/tmp/ws/ws1]
  ws2:
    database: /tmp/ws/ws2-db
    deleted: .removed
    user_acl: [$USER]
    keeptime: 7
    spaces: [/tmp/ws/ws2/1, /tmp/ws/ws2/2]
EOF
}

@test "ws_allocate grants explicit filesystem via user_acl for listed caller" {
    acl_conf
    rm -f "/tmp/ws/ws2-db/${USER}-ACLFSGRANT"
    run ws_allocate --config "$conf" -F ws2 ACLFSGRANT 5
    assert_success
    assert_output --partial "creating workspace"
    rm -f "/tmp/ws/ws2-db/${USER}-ACLFSGRANT" "$conf"
}

@test "ws_allocate denies filesystem whose user_acl excludes caller" {
    # the fix must not fail open: an ACL'd fs that does not list the caller stays denied
    acl_conf
    run ws_allocate --config "$conf" -F ws1 ACLFSDENY 5
    assert_failure
    assert_output --partial "You are not allowed to use the specified filesystem!"
    rm -f "$conf"
}

@test "ws_allocate uses caller identity on ACL filesystem without -F" {
    # no -F: the searchlist path (which already used the calling user) must find the
    # ACL-granted default filesystem
    acl_conf
    rm -f "/tmp/ws/ws2-db/${USER}-ACLSDEF"
    run ws_allocate --config "$conf" ACLSDEF 5
    assert_success
    assert_output --regexp "/tmp/ws/ws2/.*ACLSDEF"
    rm -f "/tmp/ws/ws2-db/${USER}-ACLSDEF" "$conf"
}

@test "ws_allocate extends workspace on user_acl granted filesystem" {
    acl_conf
    rm -f "/tmp/ws/ws2-db/${USER}-ACLFSEXT"
    ws_allocate --config "$conf" -F ws2 ACLFSEXT 5 >/dev/null
    run ws_allocate --config "$conf" -x -F ws2 ACLFSEXT 8
    assert_success
    assert_output --partial "extending workspace"
    rm -f "/tmp/ws/ws2-db/${USER}-ACLFSEXT" "$conf"
}

@test "ws_allocate skips unreachable space with mostspace selection" {
    rm -rf /tmp/ws/wss-dead /tmp/ws/wss-live /tmp/ws/wss-db
    mkdir -p /tmp/ws/wss-db/.removed /tmp/ws/wss-live/.removed
    echo wss > /tmp/ws/wss-db/.ws_db_magic
    run ws_allocate --config bats/ws_space.conf MOSTSPACE_TEST 1
    assert_success
    # the missing space must be reported as unusable, not compared with uninitialized statfs data
    assert_output --partial "could not determine free space of /tmp/ws/wss-dead"
    # the workspace must have landed on the reachable space, and the dead one must not be recreated
    run ws_find --config bats/ws_space.conf MOSTSPACE_TEST
    assert_output --partial "/tmp/ws/wss-live/"
    [ ! -e /tmp/ws/wss-dead ]
    ws_release --config bats/ws_space.conf MOSTSPACE_TEST
    rm -rf /tmp/ws/wss-dead /tmp/ws/wss-live /tmp/ws/wss-db
}

@test "ws_allocate refuses planted symlink at workspace path" {
    local symdir="/tmp/ws/ws1/${USER}-SYMTARGET"
    local target=/tmp/ws/symlink-target
    rm -f "$symdir"
    rm -rf "$target"
    rm -f "/tmp/ws/ws1-db/${USER}-SYMTARGET"
    mkdir -p "$target"
    chmod 755 "$target"
    ln -s "$target" "$symdir"
    run ws_allocate --config bats/ws.conf -F ws1 SYMTARGET 1
    assert_failure
    assert_output --partial "could not open workspace directory"
    # the link target must be untouched: pre-fix it was chmoded to 0700 (and chowned)
    # while the allocation appeared to succeed
    [ -d "$target" ]
    [ "$(stat -c %a "$target")" = "755" ]
    # the planted link itself is removed on the error path
    [ ! -e "$symdir" ]
    rm -f "$symdir"
    rm -rf "$target" "/tmp/ws/ws1-db/${USER}-SYMTARGET"
}

@test "ws_allocate maxuserworkspaces enforces exact limit with >= and allows reuse/extend at limit" {
    local base="/tmp/ws_quota_exact_$RANDOM"
    local conf="$base/ws.conf"
    rm -rf "$base"
    mkdir -p "$base/ws1-db/.removed" "$base/ws1/.removed"
    echo ws1 > "$base/ws1-db/.ws_db_magic"
    cat > "$conf" <<EOF
admins: [root]
adminmail: [root@a.com]
clustername: bats
dbgid: 2
dbuid: 2
duration: 31
maxextensions: 3
smtphost: localhost
default: ws1
maxuserworkspaces: 1
workspaces:
  ws1:
    database: $base/ws1-db
    deleted: .removed
    keeptime: 7
    spaces: [$base/ws1]
EOF

    # 1st workspace allowed (count 0 < 1)
    run ws_allocate --config "$conf" -F ws1 FIRSTWS 10
    assert_success

    # Reusing and extending the existing workspace at limit must still succeed
    run ws_allocate --config "$conf" -F ws1 FIRSTWS 10
    assert_success
    assert_output --partial "reusing workspace"

    run ws_allocate --yes --config "$conf" -F ws1 -x FIRSTWS 20
    assert_success
    assert_output --partial "extending workspace"

    # Creating a 2nd workspace must fail (1 >= 1; pre-fix > allowed 2 workspaces)
    run ws_allocate --config "$conf" -F ws1 SECONDWS 10
    assert_failure
    assert_output --partial "too many workspaces"
    [ ! -e "$base/ws1-db/${USER}-SECONDWS" ]

    rm -rf "$base"
}

@test "ws_allocate maxuserworkspaces counts workspaces on CREATE-only filesystems without LIST" {
    local base="/tmp/ws_quota_createonly_$RANDOM"
    local conf="$base/ws.conf"
    rm -rf "$base"
    mkdir -p "$base/ws1-db/.removed" "$base/ws1/.removed" "$base/ws2-db/.removed" "$base/ws2/.removed"
    echo ws1 > "$base/ws1-db/.ws_db_magic"
    echo ws2 > "$base/ws2-db/.ws_db_magic"
    cat > "$conf" <<EOF
admins: [root]
adminmail: [root@a.com]
clustername: bats
dbgid: 2
dbuid: 2
duration: 31
maxextensions: 3
smtphost: localhost
default: ws2
maxuserworkspaces: 1
workspaces:
  ws1:
    database: $base/ws1-db
    deleted: .removed
    keeptime: 7
    user_acl: ["+${USER}:create"]
    spaces: [$base/ws1]
  ws2:
    database: $base/ws2-db
    deleted: .removed
    keeptime: 7
    spaces: [$base/ws2]
EOF

    # Allocate 1 workspace on CREATE-only ws1 (LIST is denied)
    run ws_allocate --config "$conf" -F ws1 CREATEONLYWS 10
    assert_success

    # ws2 must still see the workspace on ws1 and reject a 2nd workspace
    run ws_allocate --config "$conf" -F ws2 OTHERFSWS 10
    assert_failure
    assert_output --partial "too many workspaces"
    [ ! -e "$base/ws2-db/${USER}-OTHERFSWS" ]

    rm -rf "$base"
}

cleanup() {
    ws_release --config bats/ws.conf $ws_name
    ws_release --config bats/ws.conf TEST
}

# root may create a workspace for another user: directory, DB entry and default group must
# belong to that user, not to root
# bats test_tags=sudo
@test "ws_allocate as root with -u creates workspace owned by that user" {
    if [ "$EUID" -ne 0 ]; then
        skip "Needs to be run as root"
    fi
    target=nobody
    target_group=$(id -gn "$target")
    dbentry="/tmp/ws/ws2-db/${target}-ROOTFOROTHER"
    rm -f "$dbentry" "/tmp/ws/ws2-db/root-ROOTFOROTHER"

    run ws_allocate --config bats/ws.conf -u "$target" ROOTFOROTHER 1
    assert_success
    assert_output --regexp "/${target}-ROOTFOROTHER"

    assert_file_exists "$dbentry"
    assert_file_not_exists "/tmp/ws/ws2-db/root-ROOTFOROTHER"
    run grep -x "user: ${target}" "$dbentry"
    assert_success

    wsdir=$(awk '/^workspace:/ {print $2}' "$dbentry")
    assert_dir_exists "$wsdir"
    [ "$(stat -c %U "$wsdir")" = "$target" ]
    [ "$(stat -c %G "$wsdir")" = "$target_group" ]

    rm -rf "$wsdir" "$dbentry"
}

# bats test_tags=sudo
@test "ws_allocate as root with -u for an unknown user fails without creating anything" {
    if [ "$EUID" -ne 0 ]; then
        skip "Needs to be run as root"
    fi
    run ws_allocate --config bats/ws.conf -u no_such_user_xyz ROOTNOUSER 1
    assert_failure
    assert_output --partial "user <no_such_user_xyz> does not exist"
    assert_file_not_exists /tmp/ws/ws2-db/no_such_user_xyz-ROOTNOUSER
    assert_file_not_exists /tmp/ws/ws2-db/root-ROOTNOUSER
    assert_not_exist /tmp/ws/ws2/1/no_such_user_xyz-ROOTNOUSER
    assert_not_exist /tmp/ws/ws2/2/no_such_user_xyz-ROOTNOUSER
}
