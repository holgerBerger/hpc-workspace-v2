setup() {
    load 'test_helper/common-setup'
    _common_setup
}

teardown() {
    chmod -R u+rwx /tmp/ws_expatomic 2>/dev/null || true
    rm -rf /tmp/ws_expspace /tmp/ws_expspace.conf /tmp/ws_expatomic /tmp/ws_expatomic.conf
}

@test "ws_expirer present" {
    which ws_expirer
}

@test "ws_expirer print version" {
    run ws_expirer --version
    assert_output --partial "ws_expirer"
    assert_success
}

@test "ws_expirer print help" {
    run ws_expirer --help
    assert_output --partial "Usage"
    assert_success
}

@test "ws_expirer dryrun" {
    run ws_expirer --config bats/ws.conf
    assert_output --partial "SIMULATING CLEANING - DRYRUN"
    assert_success
}

@test "ws_expirer not dryrun" {
    run ws_expirer --config bats/ws.conf -c
    assert_output --partial "REALLY CLEANING!"
    assert_success
}

@test "ws_expirer keep" {
    ws_allocate --config bats/ws.conf EXPIRE_TEST 1
    #ws_editdb --config bats/ws.conf --not-kidding --add-time -1 EXPIRE_TEST
    run ws_expirer --config bats/ws.conf
    assert_output --regexp 'keeping .*-EXPIRE_TEST'
    assert_success
    ws_release --config bats/ws.conf EXPIRE_TEST
}

@test "ws_expirer expire" {
    ws_allocate --config bats/ws.conf EXPIRE_TEST 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 EXPIRE_TEST
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'expiring .*-EXPIRE_TEST'
    assert_success
}

# This test does not work anymore since expied is now used
# @test "ws_expirer delete expired" {
#     ws_editdb --config bats/ws.conf --not-kidding --expired --add-time -5 EXPIRE_TES*
#     run ws_expirer --config bats/ws.conf -c
#     assert_output --regexp 'deleting DB.*-EXPIRE_TEST'
#     assert_output --regexp 'deleting directory.*-EXPIRE_TEST'
#     assert_success
# }

@test "ws_expirer released" {
    ws_allocate --config bats/ws.conf RELEASE_TEST 1
    ws_release --config bats/ws.conf RELEASE_TEST
    run ws_expirer --config bats/ws.conf --forcedeletereleased
    assert_output --regexp 'delete DB.*-EXPIRE_TEST'
    assert_output --regexp 'delete directory.*-EXPIRE_TEST'
    assert_success
    run ws_expirer --config bats/ws.conf --forcedeletereleased -c
    assert_output --regexp 'delete DB.*-EXPIRE_TEST'
    assert_output --regexp 'delete directory.*-EXPIRE_TEST'
    assert_success
    run ws_list -e --config bats/ws.conf RELEASE_TEST*
    refute_output --partial RELEASE_TEST
}

@test "ws_expirer broken DB entry" {
    cp /dev/null /tmp/ws/ws1-db/${USER}-broken
    run ws_expirer --config bats/ws.conf
    assert_output --partial "could not read"
    rm -f /tmp/ws/ws1-db/${USER}-broken
}

@test "ws_expirer with space" {
    run ws_expirer --config bats/ws.conf -s /tmp/ws/ws2/1
    # secreview #4: a filesystem that does not contain the space is no longer processed
    # at all (it used to be skipped for strays only, while its DB was expired anyway)
    assert_output --partial "restricting run to filesystem(s)"
    refute_output --partial "STRAY DIRECTORY REMOVAL for filesystem: ws1"
    assert_output --partial "only cleaning in space /tmp/ws/ws2/1"
}

@test "ws_expirer with filesystem" {
    run ws_expirer --config bats/ws.conf -F ws2
    refute_output --partial "ws1"
}

@test "ws_expirer with filesystems" {
    run ws_expirer --config bats/ws.conf -F ws1,ws2
    assert_output --partial "ws1"
    assert_output --partial "ws2"
}

@test "ws_expirer missing magic" {
    mv /tmp/ws/ws1-db/.ws_db_magic /tmp/ws/ws1-db/.ws_db_magiC
    run ws_expirer --config bats/ws.conf
    assert_output --partial "does not contain .ws_db_magic"
    assert_success
    mv /tmp/ws/ws1-db/.ws_db_magiC /tmp/ws/ws1-db/.ws_db_magic
}

@test "ws_expirer does not delete directly" {
    ws_allocate --config bats/ws.conf -F ws1 TestWS 1
    ws_editdb --config bats/ws.conf --add-time -20 -p "*TestWS*" --not-kidding
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp "keeping .* expired.*-TestWS"
}

@test "ws_expirer clean stray directories" {
    mkdir -p /tmp/ws/ws1/stray-dir
    # backdate past the stray grace time (SECREVIEW H4), otherwise the expirer
    # assumes an allocation race and leaves the young directory for the next run
    touch -m -d "2000-01-01" /tmp/ws/ws1/stray-dir
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp "move .*stray-dir"
    assert_success
    #rm -rf /tmp/ws/ws1/stray-dir
}

@test "ws_expirer send reminder mail" {
    ws_allocate --config bats/ws.conf -m $USER@localhost -r 2 REMINDER_TEST 2
    ws_editdb --config bats/ws.conf --not-kidding --add-time -1 REMINDER_TEST
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp "sending reminder mail"
    assert_success
    ws_release --config bats/ws.conf REMINDER_TEST
}

@test "ws_expirer handle bad database entries" {
    echo "invalid_entry" > /tmp/ws/ws1-db/${USER}-BAD_ENTRY
    run ws_expirer --config bats/ws.conf
    assert_output --partial "Empty file?"
    assert_success
    rm -f /tmp/ws/ws1-db/${USER}-BAD_ENTRY
}

@test "ws_expirer process multiple workspaces" {
    ws_allocate --config bats/ws.conf MULTI_TEST1 1
    ws_allocate --config bats/ws.conf MULTI_TEST2 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 MULTI_TEST1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 MULTI_TEST2
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp "expiring .*-MULTI_TEST1"
    assert_output --regexp "expiring .*-MULTI_TEST2"
    assert_success
}

# ========== Additional comprehensive tests ==========

@test "ws_expirer shows run start and end timestamps" {
    run ws_expirer --config bats/ws.conf
    assert_output --regexp "WS_EXPIRER .*RUN START"
    assert_output --regexp "WS_EXPIRER .*RUN END"
    assert_success
}

@test "ws_expirer shows expiration summary" {
    run ws_expirer --config bats/ws.conf
    assert_output --regexp "Expiration Summary.*\n.*\n.+Filesystem.*Active.*Inactive.*\n.*\n.+ws1"
    assert_success
}

@test "ws_expirer shows stray removal summary" {
    run ws_expirer --config bats/ws.conf
    assert_output --regexp "Stray Summary.*\n.*\n.+Filesystem.*Active.*Inactive.*\n.*\n.+ws1"
    assert_success
}

@test "ws_expirer dryrun does not move expired workspace" {
    ws_allocate --config bats/ws.conf DRYRUN_EXP_TEST 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 DRYRUN_EXP_TEST
    local ws_path=$(ws_find --config bats/ws.conf DRYRUN_EXP_TEST)
    run ws_expirer --config bats/ws.conf
    # Workspace should still exist in original location in dryrun mode
    [ -d "$ws_path" ]
    assert_success
    ws_release --config bats/ws.conf DRYRUN_EXP_TEST
}

@test "ws_expirer moves expired workspace to deleted directory" {
    ws_allocate --config bats/ws.conf -F ws1 MOVED_TEST 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -2 -F ws1 MOVED_TEST
    local ws_path=$(ws_find -F ws1 --config bats/ws.conf MOVED_TEST )
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'expiring .*-MOVED_TEST'
    # Original workspace should not exist
    assert_dir_not_exists $ws_path
    # Should exist in deleted directory
    #[ -d "/tmp/ws/ws2/*/.removed/*MOVED_TEST*" ]
    assert_dir_exists /tmp/ws/ws1/.removed/*MOVED_TEST*
    assert_success
}

@test "ws_expirer appends timestamp to moved workspace" {
    ws_allocate --config bats/ws.conf TIMESTAMP_TEST 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 TIMESTAMP_TEST
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'expiring .*-TIMESTAMP_TEST'
    # Check that a file with timestamp suffix exists in deleted directory
    run ls /tmp/ws/ws2/*/.removed/*TIMESTAMP_TEST*
    assert_success
}

@test "ws_expirer handles invalid filesystem gracefully" {
    run ws_expirer --config bats/ws.conf -F nonexistent_fs
    # Should not process non-existent filesystem
    refute_output --partial "Checking DB for workspaces to be expired for filesystem nonexistent_fs"
    assert_success
}

@test "ws_expirer filters multiple filesystems correctly" {
    run ws_expirer --config bats/ws.conf -F ws1
    assert_output --partial "ws1"
    refute_output --regexp "Checking DB.*ws2"
    assert_success
}

@test "ws_expirer keeps workspace within keeptime after expiration" {
    ws_allocate --config bats/ws.conf KEEPTIME_TEST 1
    # Expire it but within keeptime (7 days)
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 KEEPTIME_TEST
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'expiring .*-KEEPTIME_TEST'
    assert_success
    # Run again - should keep the restorable workspace
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'keeping .* expired.*-KEEPTIME_TEST'
    assert_success
}

@test "ws_expirer deletes workspace beyond keeptime" {
    ws_allocate --config bats/ws.conf BEYOND_KEEPTIME 1
    # Expire and move beyond keeptime (7 days in config)
    ws_editdb --config bats/ws.conf --not-kidding --add-time -10 BEYOND_KEEPTIME
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'expiring .*-BEYOND_KEEPTIME'
    assert_success
    # Manually edit deleted DB entry to be beyond keeptime
    ws_editdb --config bats/ws.conf --not-kidding --expired --add-time-expired -10 "*BEYOND_KEEPTIME*"
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'delete DB.*BEYOND_KEEPTIME'
    assert_success
}

@test "ws_expirer processes stray directories without dash" {
    # Create a stray directory without dash (won't match *-* pattern)
    mkdir -p /tmp/ws/ws1/nodash
    run ws_expirer --config bats/ws.conf -c
    # Should not process directories without dash in name
    assert_output --regexp "warning:.*nodash"
    assert_output --partial "directories not matching pattern"
    [ -d "/tmp/ws/ws1/nodash" ]
    rm -rf /tmp/ws/ws1/nodash
}

@test "ws_expirer finds stray directory with dash" {
    mkdir -p /tmp/ws/ws1/user-stray
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp "stray workspace.*user-stray"
    assert_success
}

@test "ws_expirer counts valid and invalid workspaces" {
    ws_allocate --config bats/ws.conf VALID_COUNT1 1
    ws_allocate --config bats/ws.conf VALID_COUNT2 1
    mkdir -p /tmp/ws/ws1/stray-invalid
    run ws_expirer --config bats/ws.conf
    assert_output --regexp "valid.*invalid directories found"
    assert_success
    ws_release --config bats/ws.conf VALID_COUNT1
    ws_release --config bats/ws.conf VALID_COUNT2
}

@test "ws_expirer dryrun shows what would be moved" {
    mkdir -p /tmp/ws/ws1/test-dryrun-move
    # backdate past the stray grace time (SECREVIEW H4), otherwise the expirer
    # assumes an allocation race and never reports the move
    touch -m -d "2000-01-01" /tmp/ws/ws1/test-dryrun-move
    run ws_expirer --config bats/ws.conf
    assert_output --regexp "would move.*test-dryrun-move"
    # Directory should still exist after dryrun
    [ -d "/tmp/ws/ws1/test-dryrun-move" ]
    rm -rf /tmp/ws/ws1/test-dryrun-move
}

@test "ws_expirer sends reminder before expiration" {
    ws_allocate --config bats/ws.conf -m $USER@localhost -r 3 REMIND_EARLY 3
    ws_editdb --config bats/ws.conf --not-kidding --add-time -2 REMIND_EARLY
    run ws_expirer --config bats/ws.conf -c
    # Should send reminder as we're within 3-day reminder window
    assert_output --regexp "sending reminder mail.*REMIND_EARLY"
    assert_success
    ws_release --config bats/ws.conf REMIND_EARLY
}

@test "ws_expirer no reminder when not in reminder window" {
    ws_allocate --config bats/ws.conf -m $USER@localhost -r 1 NO_REMIND_TEST 10
    run ws_expirer --config bats/ws.conf -c
    # Should not send reminder as expiration is far away
    refute_output --regexp "sending reminder mail.*NO_REMIND_TEST"
    assert_success
    ws_release --config bats/ws.conf NO_REMIND_TEST
}

@test "ws_expirer handles bad expiration value" {
    # Create a workspace and corrupt its expiration
    ws_allocate --config bats/ws.conf BAD_EXP_TEST 1
    local db_file=$(find /tmp/ws/ws2-db -name "*BAD_EXP_TEST" | head -1)
    # Inject bad expiration value (0 or negative)
    sed -i 's/expiration: [0-9]*/expiration: 0/' "$db_file"
    run ws_expirer --config bats/ws.conf
    assert_output --partial "bad expiration"
    assert_success
    ws_release --config bats/ws.conf BAD_EXP_TEST
}

@test "ws_expirer cleans stray deleted directories" {
    # Create a directory in deleted that has no DB entry
    mkdir -p "/tmp/ws/ws1/.removed/${USER}-orphan-deleted-123456"
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp "stray removed workspace.*orphan-deleted"
    assert_success
}

@test "ws_expirer logs deleted workspace information" {
    ws_allocate --config bats/ws.conf LOG_DELETE_TEST 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -10 LOG_DELETE_TEST
    run ws_expirer --config bats/ws.conf -c
    # First run expires it
    assert_output --regexp 'expiring .*LOG_DELETE_TEST'
    # Edit to be beyond keeptime
    ws_editdb --config bats/ws.conf --not-kidding --expired --add-time-expired -30 "*LOG_DELETE_TEST*"
    run ws_expirer --config bats/ws.conf -c --forcedeletereleased
    # Should show deletion info
    assert_output --regexp 'delete DB.*LOG_DELETE_TEST'
    assert_output --regexp 'delete directory.*LOG_DELETE_TEST'
    assert_success
}

@test "ws_expirer handles missing config file gracefully" {
    run ws_expirer --config /nonexistent/config.conf
    assert_output --partial "No valid config file found"
    assert_failure
}

@test "ws_expirer respects space filter for stray cleanup" {
    mkdir -p /tmp/ws/ws2/1/space-filtered-stray
    mkdir -p /tmp/ws/ws2/2/space-unfiltered-stray
    run ws_expirer --config bats/ws.conf -s /tmp/ws/ws2/1 -c
    assert_output --regexp "stray.*space-filtered-stray"
    refute_output --partial "space-unfiltered-stray"
    assert_success
    # Cleanup
    rm -rf /tmp/ws/ws2/1/space-filtered-stray
    rm -rf /tmp/ws/ws2/2/space-unfiltered-stray
}

@test "ws_expirer reports correct kept and expired counts" {
    ws_allocate --config bats/ws.conf COUNT_KEEP1 10
    ws_allocate --config bats/ws.conf COUNT_KEEP2 10
    ws_allocate --config bats/ws.conf COUNT_EXP1 1
    ws_allocate --config bats/ws.conf COUNT_EXP2 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 COUNT_EXP1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -5 COUNT_EXP2
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp "2 workspaces expired.*kept"
    assert_success
    ws_release --config bats/ws.conf COUNT_KEEP1
    ws_release --config bats/ws.conf COUNT_KEEP2
}

@test "ws_expirer handles multiple bad DB entries" {
    echo "invalid1" > /tmp/ws/ws1-db/${USER}-BAD_MULTI1
    echo "invalid2" > /tmp/ws/ws1-db/${USER}-BAD_MULTI2
    echo "invalid3" > /tmp/ws/ws1-db/${USER}-BAD_MULTI3
    run ws_expirer --config bats/ws.conf
    assert_output --partial "Empty file?"
    assert_output --partial "skipping db entry"
    assert_success
    rm -f /tmp/ws/ws1-db/${USER}-BAD_MULTI1
    rm -f /tmp/ws/ws1-db/${USER}-BAD_MULTI2
    rm -f /tmp/ws/ws1-db/${USER}-BAD_MULTI3
}

@test "ws_expirer debug flag produces debug output" {
    ws_allocate --config bats/ws.conf DEBUG_TEST 1
    run ws_expirer --config bats/ws.conf --debug -c
    # Should see debug output when debugflag is set
    assert_output --regexp "expiring|keeping"
    assert_success
    ws_release --config bats/ws.conf DEBUG_TEST
}

@test "ws_expirer trace flag produces trace output" {
    run ws_expirer --config bats/ws.conf --trace
    # Trace should produce more verbose output
    assert_success
}

@test "ws_expirer handles corrupted YAML DB entry" {
    ws_allocate --config bats/ws.conf CORRUPT_TEST 1
    local db_file=$(find /tmp/ws/ws2-db -name "*CORRUPT_TEST" | head -1)
    # Inject corrupted YAML
    echo "invalid: yaml: content: without: proper: structure" > "$db_file"
    run ws_expirer --config bats/ws.conf
    assert_output --partial "YAML parse error"
    assert_success
    rm -f "$db_file"
}

@test "ws_expirer error mail on database failure" {
    # Temporarily move the DB to trigger DatabaseException
    mv /tmp/ws/ws1-db /tmp/ws/ws1-db.tmp
    mkdir -p /tmp/ws/ws1-db
    run ws_expirer --config bats/ws.conf
    assert_output --partial "skipping, to avoid data loss"
    assert_success
    rm -rf /tmp/ws/ws1-db
    mv /tmp/ws/ws1-db.tmp /tmp/ws/ws1-db
}

@test "ws_expirer email sending failure handled gracefully" {
    ws_allocate --config bats/ws.conf -r 1 -m ${USER}-NO@localhost EMAIL_FAIL_TEST 1
    sleep 1
    run ws_expirer --config bats/ws.conf -c
    # Should continue processing even if email sending fails
    assert_output --partial "Failed to send email"
    assert_success
    ws_release --config bats/ws.conf EMAIL_FAIL_TEST
}

@test "ws_expirer zero expiration marked as bad" {
    ws_allocate --config bats/ws.conf ZERO_EXP_TEST 1
    local db_file=$(find /tmp/ws/ws2-db -name "*ZERO_EXP_TEST" | head -1)
    # Set expiration to 0 (invalid)
    sed -i 's/expiration: [0-9]*/expiration: 0/' "$db_file"
    run ws_expirer --config bats/ws.conf
    assert_output --partial "bad expiration"
    assert_success
    ws_release --config bats/ws.conf ZERO_EXP_TEST
}

@test "ws_expirer negative expiration marked as bad" {
    ws_allocate --config bats/ws.conf NEG_EXP_TEST 1
    local db_file=$(find /tmp/ws/ws2-db -name "*NEG_EXP_TEST" | head -1)
    # Set expiration to negative value
    sed -i 's/expiration: [0-9]*/expiration: -1/' "$db_file"
    run ws_expirer --config bats/ws.conf
    assert_output --partial "bad expiration"
    assert_success
    ws_release --config bats/ws.conf NEG_EXP_TEST
}

@test "ws_expirer expired workspace moved to deleted with timestamp" {
    ws_allocate --config bats/ws.conf -F ws1 TIMESTAMP_MOVE_TEST 1
    ws_editdb --config bats/ws.conf -F ws1 --not-kidding --add-time -5 TIMESTAMP_MOVE_TEST
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'expiring .*-TIMESTAMP_MOVE_TEST'
    # Check that the workspace was moved with a timestamp suffix
    run ls /tmp/ws/ws1/.removed/*TIMESTAMP_MOVE_TEST-*
    assert_success
}

# ========== keeptime vs releasekeeptime fix tests ==========

@test "ws_expirer expired workspace respects keeptime not releasekeeptime" {
    # Verifies that an expired (not user-released) workspace uses keeptime (7 days from config),
    # not releasekeeptime (1 hour). With the old buggy code, --forcedeletereleased
    # (which sets releasekeeptime=0) would also delete expired workspaces due to the
    # OR condition in the deletion check. The fix separates the two paths.
    ws_allocate --config bats/ws.conf -F ws1 KT_EXPIRED_TEST 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -2 KT_EXPIRED_TEST
    # Move workspace to deleted state by expiring it
    ws_expirer --config bats/ws.conf -c
    # Run with --forcedeletereleased (sets releasekeeptime=0).
    # The expired workspace should still be kept because it was NOT released by user
    # and is still within keeptime (7 days in config).
    run ws_expirer --config bats/ws.conf -c --forcedeletereleased
    assert_output --regexp "keeping .*expired.*KT_EXPIRED_TEST"
    # refute_output --regexp "delete.*KT_EXPIRED_TEST"
    assert_success
}

@test "ws_expirer released workspace uses releasekeeptime not keeptime" {
    # Verifies that a user-released workspace uses releasekeeptime (set to 0 by
    # --forcedeletereleased), not keeptime (7 days). This confirms the released
    # workspace path in the fix is still working correctly.
    ws_allocate --config bats/ws.conf -F ws1 KT_RELEASED_TEST 1
    ws_release --config bats/ws.conf KT_RELEASED_TEST
    # --forcedeletereleased sets releasekeeptime=0, so the released workspace should
    # be deleted immediately (not kept for 7 days like an expired workspace would be)
    run ws_expirer --config bats/ws.conf -c --forcedeletereleased
    assert_output --regexp "delete DB.*KT_RELEASED_TEST"
    assert_success
}

# ========== Expiration Mail ==========

@test "ws_expirer fs sets ExpirationMail" {
    [ -f ~/.ws_user.conf ] && mv -f ~/.ws_user.conf ~/.ws_user.conf_testbackup
    echo "mail: $USER@localhost" > ~/.ws_user.conf
    ws_allocate --config bats/ws_mail.conf -F ws1 EXPIRATIONMAIL
    ws_editdb --config bats/ws_mail.conf --add-time -40 -F ws1 --not-kidding
    run ws_expirer --config bats/ws_mail.conf -c 
    assert_output --regexp "sending expiration mail to"
    assert_success
    rm -f ~/.ws_user.conf
    if [ -f ~/.ws_user.conf_testbackup ]; then mv -f ~/.ws_user.conf_testbackup ~/.ws_user.conf; fi
}

@test "ws_expirer fs sets ExpirationMail, user revokes" {
    [ -f ~/.ws_user.conf ] && mv -f ~/.ws_user.conf ~/.ws_user.conf_testbackup
    echo "mail: $USER@localhost" > ~/.ws_user.conf
    echo "expirationmail: false" >> ~/.ws_user.conf
    ws_allocate --config bats/ws_mail.conf -F ws1 EXPIRATIONMAIL
    ws_editdb --config bats/ws_mail.conf --add-time -40 -F ws1 --not-kidding
    run ws_expirer --config bats/ws_mail.conf -c
    refute_output --regexp "sending expiration mail to"
    assert_success
    rm -f ~/.ws_user.conf
    if [ -f ~/.ws_user.conf_testbackup ]; then mv -f ~/.ws_user.conf_testbackup ~/.ws_user.conf; fi
}

@test "ws_expirer never overwrites existing deleted entries" {
    local id="$USER-COLLIDE_TEST"
    rm -f /tmp/ws/ws1-db/.removed/${id}-*
    rm -rf /tmp/ws/ws1/.removed/${id}-*
    ws_allocate --config bats/ws.conf -F ws1 COLLIDE_TEST 1
    ws_editdb --config bats/ws.conf --not-kidding --add-time -2 -F ws1 COLLIDE_TEST
    local t0=$(date +%s)
    # occupy the next few second-granularity expiry names in the DB deleted area,
    # so the expirer has to roll over to a free name instead of clobbering
    for i in 0 1 2; do
        echo "old record $i" > "/tmp/ws/ws1-db/.removed/${id}-$((t0 + i))"
    done
    run ws_expirer --config bats/ws.conf -c
    assert_output --regexp 'expiring .*-COLLIDE_TEST'
    assert_success
    # none of the pre-existing deleted entries were truncated
    for i in 0 1 2; do
        run cat "/tmp/ws/ws1-db/.removed/${id}-$((t0 + i))"
        assert_output "old record $i"
    done
    # the live entry is gone, and exactly one new (rolled-over) deleted entry appeared
    [ ! -f "/tmp/ws/ws1-db/${id}" ]
    local files=(/tmp/ws/ws1-db/.removed/${id}-*)
    [ "${#files[@]}" -eq 4 ]
    # the workspace directory moved under the same rolled-over name
    local wsfiles=(/tmp/ws/ws1/.removed/${id}-*)
    [ "${#wsfiles[@]}" -eq 1 ]
    [ "${wsfiles[0]##*-}" = "${files[3]##*-}" ]
    rm -f /tmp/ws/ws1-db/.removed/${id}-*
    rm -rf /tmp/ws/ws1/.removed/${id}-*
}

# ---------------------------------------------------------------------------
# nanochonk finding #4: -s must restrict ALL phases (stray cleanup, DB
# expiration, deletion of expired entries), not only the stray scan, and an
# unknown space must be rejected before any mutation.
#
# The fixture has one filesystem "expfs" with two spaces (sp1, sp2) plus a
# second filesystem "otherfs", so filtering has to happen within a filesystem
# as well as across the filesystem list.
# ---------------------------------------------------------------------------

exp_conf() {
    local keeptime="${1:-7}"
    conf=/tmp/ws_expspace.conf
    rm -rf /tmp/ws_expspace "$conf"
    mkdir -p /tmp/ws_expspace/db/.removed /tmp/ws_expspace/db2/.removed
    mkdir -p /tmp/ws_expspace/sp1/.removed /tmp/ws_expspace/sp2/.removed /tmp/ws_expspace/other/.removed
    echo expfs > /tmp/ws_expspace/db/.ws_db_magic
    echo otherfs > /tmp/ws_expspace/db2/.ws_db_magic
    cat > "$conf" <<EOF
admins: [root]
adminmail: [root@a.com]
clustername: bats
dbgid: $(id -g)
dbuid: $(id -u)
duration: 10
maxextensions: 3
smtphost: localhost
mail_from: root@localhost
default: expfs
expirerlogpath: /tmp/ws_expirer.log
deldirtimeout: 1
workspaces:
  expfs:
    database: /tmp/ws_expspace/db
    deleted: .removed
    keeptime: $keeptime
    spaceselection: uid
    spaces: [/tmp/ws_expspace/sp1, /tmp/ws_expspace/sp2]
  otherfs:
    database: /tmp/ws_expspace/db2
    deleted: .removed
    keeptime: $keeptime
    spaces: [/tmp/ws_expspace/other]
EOF
}

# allocate "$1" and move directory and DB workspace field into the requested
# space "$2" (sp1|sp2) if it did not land there (space selection is random)
exp_alloc() {
    ws_allocate --config "$conf" "$1" 1 > /dev/null
    local want="/tmp/ws_expspace/$2/${USER}-$1"
    if [ ! -d "$want" ]; then
        local dir
        dir=$(find /tmp/ws_expspace/sp1 /tmp/ws_expspace/sp2 -maxdepth 1 -name "${USER}-$1")
        mv "$dir" "$want"
        sed -i "s|workspace: .*$|workspace: $want|" "/tmp/ws_expspace/db/${USER}-$1"
    fi
}

exp_expire() {
    ws_editdb --config "$conf" --not-kidding --add-time -5 "$1" > /dev/null
}


@test "ws_expirer -s restricts DB expiration to the given space" {
    exp_conf 7
    exp_alloc EXPS_A sp1
    exp_alloc EXPS_B sp2
    exp_expire EXPS_A
    exp_expire EXPS_B

    run ws_expirer --config "$conf" -s /tmp/ws_expspace/sp1 -c
    assert_success
    # only the workspace in the selected space is expired...
    assert_output --regexp 'expiring .*-EXPS_A'
    refute_output --regexp 'expiring .*-EXPS_B'
    # ...and the other space's directory and live DB entry stay untouched
    assert_dir_exists "/tmp/ws_expspace/sp2/${USER}-EXPS_B"
    assert_file_exists "/tmp/ws_expspace/db/${USER}-EXPS_B"
}

@test "ws_expirer -s restricts deletion of expired workspaces to the given space" {
    exp_conf 0
    exp_alloc EXPS_D1 sp1
    exp_alloc EXPS_D2 sp2
    exp_expire EXPS_D1
    exp_expire EXPS_D2

    # first run: only the workspace in the selected space is expired
    run ws_expirer --config "$conf" -s /tmp/ws_expspace/sp1 -c
    assert_success
    assert_output --regexp 'expiring .*EXPS_D1'
    refute_output --partial 'EXPS_D2'

    # even with keeptime 0 the deletion happens only in a later run (the
    # expired timestamp is set to now during expiration), so backdate it
    sed -i "s/^expired: .*/expired: 1000000000/" "/tmp/ws_expspace/db/.removed/${USER}-EXPS_D1-"*

    # second run: the selected space's entry is deleted, the other is untouched
    run ws_expirer --config "$conf" -s /tmp/ws_expspace/sp1 -c
    assert_success
    assert_output --regexp 'delete DB entry.*EXPS_D1'
    refute_output --partial 'EXPS_D2'
    run ls /tmp/ws_expspace/db/.removed/
    refute_output --partial 'EXPS_D1'
    run ls /tmp/ws_expspace/sp1/.removed/
    refute_output --partial 'EXPS_D1'
    assert_dir_exists "/tmp/ws_expspace/sp2/${USER}-EXPS_D2"
    assert_file_exists "/tmp/ws_expspace/db/${USER}-EXPS_D2"
}

@test "ws_expirer -s rejects an unknown space before making changes" {
    exp_conf 7
    exp_alloc EXPS_KEEP sp1
    exp_expire EXPS_KEEP

    run ws_expirer --config "$conf" -s /tmp/ws_expspace/nosuch -c
    assert_failure
    assert_output --partial "is not a configured space of any processed filesystem"
    # the run must abort before any phase or mutation
    refute_output --partial "RUN START"
    assert_dir_exists "/tmp/ws_expspace/sp1/${USER}-EXPS_KEEP"
}

@test "ws_expirer -s rejects a space that is not in the -F selected filesystem" {
    exp_conf 7
    exp_alloc EXPS_O2 sp1

    run ws_expirer --config "$conf" -F otherfs -s /tmp/ws_expspace/sp1 -c
    assert_failure
    assert_output --partial "is not a configured space of any processed filesystem"
    refute_output --partial "RUN START"
}

@test "ws_expirer -s with -F processes only the filesystem containing the space" {
    exp_conf 7
    exp_alloc EXPS_S sp1
    ws_allocate --config "$conf" -F otherfs EXPS_O 1 > /dev/null
    exp_expire EXPS_S
    ws_editdb --config "$conf" --not-kidding --add-time -5 EXPS_O > /dev/null

    run ws_expirer --config "$conf" -F otherfs,expfs -s /tmp/ws_expspace/sp1 -c
    assert_success
    # expfs (has the space) is processed, otherfs (does not) is skipped entirely
    assert_output --regexp 'expiring .*-EXPS_S'
    refute_output --regexp 'expiring .*-EXPS_O'
    assert_dir_exists "/tmp/ws_expspace/other/${USER}-EXPS_O"
}

exp_atomic_conf() {
    local keeptime="${1:-7}"
    conf=/tmp/ws_expatomic.conf
    rm -rf /tmp/ws_expatomic "$conf"
    mkdir -p /tmp/ws_expatomic/db/.removed /tmp/ws_expatomic/sp/.removed
    echo expat > /tmp/ws_expatomic/db/.ws_db_magic
    cat > "$conf" <<EOF
admins: [root]
adminmail: [root@a.com]
clustername: bats
dbgid: $(id -g)
dbuid: $(id -u)
duration: 10
maxextensions: 3
smtphost: localhost
mail_from: root@localhost
default: expat
expirerlogpath: /tmp/ws_expirer.log
deldirtimeout: 1
workspaces:
  expat:
    database: /tmp/ws_expatomic/db
    deleted: .removed
    keeptime: $keeptime
    spaces: [/tmp/ws_expatomic/sp]
EOF
}

@test "ws_expirer rolls back DB expiration when workspace directory move fails" {
    exp_atomic_conf 7
    wsdir=$(ws_allocate --config "$conf" EXP_MVFAIL 1)
    touch -m -d "2000-01-01" "$wsdir"
    ws_editdb --config "$conf" --not-kidding --add-time -5 EXP_MVFAIL > /dev/null
    chmod 0500 /tmp/ws_expatomic/sp/.removed

    run ws_expirer --config "$conf" -c
    assert_success
    assert_output --partial "rolling back DB expiration"

    # live DB entry and workspace directory are preserved; no split-brain entry in .removed
    # (.write-tmp/ is the DB layer's atomic-write staging directory, not an entry)
    assert_file_exists "/tmp/ws_expatomic/db/${USER}-EXP_MVFAIL"
    [ -z "$(ls -A /tmp/ws_expatomic/db/.removed/ | grep -v '^\.write-tmp$')" ]
    assert_dir_exists "$wsdir"

    # restoring permissions lets the next run expire it normally (not as a stray!)
    chmod 0700 /tmp/ws_expatomic/sp/.removed
    run ws_expirer --config "$conf" -c
    assert_success
    refute_output --partial "stray workspace"
    assert_output --regexp 'expiring .*-EXP_MVFAIL'
    assert_file_not_exist "/tmp/ws_expatomic/db/${USER}-EXP_MVFAIL"
    assert_dir_not_exists "$wsdir"
}

@test "ws_expirer skips directory removal when DB deleteEntry fails" {
    exp_atomic_conf 0
    wsdir=$(ws_allocate --config "$conf" EXP_DBDELFAIL 1)
    ws_editdb --config "$conf" --not-kidding --add-time -5 EXP_DBDELFAIL > /dev/null
    run ws_expirer --config "$conf" -c
    assert_success

    sed -i "s/^expired: .*/expired: 1000000000/" "/tmp/ws_expatomic/db/.removed/${USER}-EXP_DBDELFAIL-"*
    chmod 0500 /tmp/ws_expatomic/db/.removed

    run ws_expirer --config "$conf" -c
    assert_success
    assert_output --partial "failed to delete DB entry"
    assert_output --partial "skipping directory deletion"
    # both DB entry and deleted workspace directory remain intact
    [ -n "$(ls -A /tmp/ws_expatomic/db/.removed/)" ]
    [ -n "$(ls -A /tmp/ws_expatomic/sp/.removed/)" ]
}
