#!/usr/bin/env bats
#
# ACL EXTEND-intent regressions for ws_allocate (secreview finding #3).
#
# Before the fix, ws_allocate validated extensions against the CREATE intent: an
# explicit "-user:extend" deny was bypassed when -F named the filesystem
# (fail-open), and an extend-only user was blocked from extending by the up-front
# CREATE filesystem check (fail-closed).

setup() {
  load 'test_helper/common-setup'
  _common_setup
}

setup_file() {
  load 'test_helper/common-setup'
  _common_setup

  mkdir -p /tmp/ws_acl_extend/ws1-db /tmp/ws_acl_extend/ws1/.removed
  mkdir -p /tmp/ws_acl_extend/ws2-db /tmp/ws_acl_extend/ws2/.removed
  echo ws1 > /tmp/ws_acl_extend/ws1-db/.ws_db_magic
  echo ws2 > /tmp/ws_acl_extend/ws2-db/.ws_db_magic

  rm -f "/tmp/ws_acl_extend/ws1-db/${USER}-ACLEXTTARGET"
  rm -rf /tmp/ws_acl_extend/ws1/ACLEXTTARGET

  # create the workspace all extension tests operate on, with all rights granted
  acl_conf "\"$USER\""
  ws_allocate --config "$conf" -F ws1 ACLEXTTARGET 5 >/dev/null
}

teardown_file() {
  rm -rf /tmp/ws_acl_extend /tmp/ws_acl_extend.conf
}

# Write a two-filesystem config; $1 is the YAML sequence body of ws1's user_acl,
# $2 the same for ws2 (defaults to $1).
acl_conf() {
  conf=/tmp/ws_acl_extend.conf
  cat > "$conf" <<EOF
admins: [root]
adminmail: [root@a.com]
clustername: bats
dbgid: 2
dbuid: 2
duration: 10
maxextensions: 5
smtphost: localhost
mail_from: root@localhost
default: ws1
workspaces:
  ws1:
    database: /tmp/ws_acl_extend/ws1-db
    deleted: .removed
    keeptime: 7
    user_acl: [$1]
    spaces: [/tmp/ws_acl_extend/ws1]
  ws2:
    database: /tmp/ws_acl_extend/ws2-db
    deleted: .removed
    keeptime: 7
    user_acl: [${2:-$1}]
    spaces: [/tmp/ws_acl_extend/ws2]
EOF
}

@test "workspace fixture exists" {
  assert_file_exist "/tmp/ws_acl_extend/ws1-db/${USER}-ACLEXTTARGET"
}

@test "ws_allocate -x -F is denied when no filesystem grants extend" {
  # pre-fix the up-front CREATE check passed this through and the extension succeeded
  acl_conf "\"$USER:list,use,create,release,restore\""
  run ws_allocate --yes --config "$conf" -x -F ws1 ACLEXTTARGET 8
  assert_failure
  assert_output --partial "no valid filesystems in configuration"
}

@test "ws_allocate -x -F honours an explicit extend deny on the target" {
  # extend denied on ws1 (deny wins over the all-intents grant), still granted on ws2,
  # so the up-front check passes and validateFsAndGroup must reject ws1 for EXTEND
  acl_conf "\"$USER\", \"-$USER:extend\"" "\"$USER\""
  run ws_allocate --yes --config "$conf" -x -F ws1 ACLEXTTARGET 8
  assert_failure
  assert_output --partial "You are not allowed to use the specified filesystem!"
}

@test "ws_allocate -x -F allows an extend-only user" {
  # pre-fix the up-front CREATE filesystem check blocked this with 255
  acl_conf "\"$USER:list,extend\""
  run ws_allocate --yes --config "$conf" -x -F ws1 ACLEXTTARGET 8
  assert_success
  assert_output --partial "extending workspace"
}

@test "ws_allocate -x without -F allows an extend-only user" {
  acl_conf "\"$USER:list,extend\""
  run ws_allocate --yes --config "$conf" -x ACLEXTTARGET 8
  assert_success
  assert_output --partial "extending workspace"
}

@test "new allocation still requires CREATE" {
  acl_conf "\"$USER:list,extend\""
  rm -f "/tmp/ws_acl_extend/ws1-db/${USER}-NEWNEEDSCREATE"
  run ws_allocate --yes --config "$conf" -F ws1 NEWNEEDSCREATE 5
  assert_failure
  assert_output --partial "no valid filesystems in configuration"
  assert_file_not_exist "/tmp/ws_acl_extend/ws1-db/${USER}-NEWNEEDSCREATE"
}

@test "new allocation -F honours per-filesystem CREATE" {
  # has create on ws2 but not ws1: the -F ws1 check must use the specific message
  acl_conf "\"$USER:list,extend\"" "\"$USER\""
  rm -f "/tmp/ws_acl_extend/ws1-db/${USER}-NEWFSFORBID"
  run ws_allocate --yes --config "$conf" -F ws1 NEWFSFORBID 5
  assert_failure
  assert_output --partial "You are not allowed to use the specified filesystem!"
  assert_file_not_exist "/tmp/ws_acl_extend/ws1-db/${USER}-NEWFSFORBID"
}
