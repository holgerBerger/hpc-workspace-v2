#include <algorithm>
#include <atomic>
#include <set>
#include <string>
#include <thread>
#include <vector>

#include <grp.h>
#include <pwd.h>
#include <unistd.h>

#include <catch2/catch_test_macros.hpp>

#include "../src/caps.h"
#include "../src/user.h"

// these globals are referenced by ws_common; provide the same definitions the other
// unit-test binaries use so this binary links without pulling in a real logging setup
bool debugflag = false;
bool traceflag = false;
int debuglevel = 0;

// init caps here, when euid!=uid
Cap caps{};

TEST_CASE("user::exists", "[user]") {
    // "root" is guaranteed present in the passwd database
    REQUIRE(user::exists("root"));
    // a name that can not be a valid POSIX user must be absent
    REQUIRE_FALSE(user::exists("this_user_does_not_exist_9f3a"));
    REQUIRE_FALSE(user::exists(""));
}

TEST_CASE("user::getUsername", "[user]") {
    const std::string name = user::getUsername();
    REQUIRE_FALSE(name.empty());
    // must match the passwd entry for the real user id of this process
    const struct passwd* pw = getpwuid(getuid());
    REQUIRE(pw != nullptr);
    REQUIRE(name == std::string(pw->pw_name));
}

TEST_CASE("user::getUserhome", "[user]") {
    SECTION("current user") {
        const struct passwd* pw = getpwuid(getuid());
        REQUIRE(pw != nullptr);
        REQUIRE(user::getUserhome() == std::string(pw->pw_dir));
    }

    SECTION("named user") {
        const struct passwd* root = getpwnam("root");
        REQUIRE(root != nullptr);
        REQUIRE(user::getUserhome("root") == std::string(root->pw_dir));
    }

    SECTION("unknown user returns empty, not a crash") {
        // regression: getUserhome(name) must not abort for a name absent from passwd
        REQUIRE(user::getUserhome("this_user_does_not_exist_9f3a") == "");
    }
}

TEST_CASE("user::isRoot", "[user]") {
    // deterministically tied to the real uid of the running process (tests run in user mode)
    REQUIRE(user::isRoot() == (getuid() == 0));
}

TEST_CASE("user::setuid checks", "[user]") {
    REQUIRE(user::isnotSetuid() == (getuid() == geteuid()));
    REQUIRE(user::isSetuid() == (getuid() != geteuid()));
    // the two are exact complements
    REQUIRE(user::isSetuid() != user::isnotSetuid());
}

TEST_CASE("user::getGroupname", "[user]") {
    const std::string grp = user::getGroupname();
    REQUIRE_FALSE(grp.empty());
    const struct group* g = getgrgid(getegid());
    REQUIRE(g != nullptr);
    REQUIRE(grp == std::string(g->gr_name));
}

TEST_CASE("user::getGroupname(username)", "[user]") {
    SECTION("known user returns the primary group from passwd") {
        const struct passwd* pw = getpwuid(getuid());
        REQUIRE(pw != nullptr);
        const struct group* g = getgrgid(pw->pw_gid);
        REQUIRE(g != nullptr);
        REQUIRE(user::getGroupname(pw->pw_name) == std::string(g->gr_name));
    }
    SECTION("unknown user returns empty, not a crash") {
        REQUIRE(user::getGroupname("no_such_user_hopefully_xyz").empty());
    }
}

TEST_CASE("user::getGrouplist", "[user]") {
    const std::vector<std::string> groups = user::getGrouplist();
    // every returned name must be resolvable in the group database
    for (const auto& g : groups) {
        REQUIRE(getgrnam(g.c_str()) != nullptr);
    }
    // belt (nanochonk finding 2): POSIX leaves it unspecified whether getgroups() includes the
    // effective GID, so getGrouplist() must add it itself - a group missing from the list makes
    // its configuration ACL entry invisible to Config::hasAccess()
    const struct group* eg = getgrgid(getegid());
    if (eg != nullptr) {
        REQUIRE(std::find(groups.begin(), groups.end(), std::string(eg->gr_name)) != groups.end());
    }
}

TEST_CASE("user::getAclGroupList", "[user]") {
    const std::string me = user::getUsername();
    const std::vector<std::string> session = user::getGrouplist();
    const std::vector<std::string> acl = user::getAclGroupList(me);

    SECTION("is a superset of the session group list") {
        for (const auto& g : session)
            REQUIRE(std::find(acl.begin(), acl.end(), g) != acl.end());
    }

    SECTION("contains all NSS memberships of the user (incl. primary group)") {
        for (const auto& g : user::getUserGroupList(me))
            REQUIRE(std::find(acl.begin(), acl.end(), g) != acl.end());
        const std::string primary = user::getGroupname(me);
        REQUIRE_FALSE(primary.empty());
        REQUIRE(std::find(acl.begin(), acl.end(), primary) != acl.end());
    }

    SECTION("no duplicates despite the union") {
        const std::set<std::string> uniq(acl.begin(), acl.end());
        REQUIRE(uniq.size() == acl.size());
    }

    SECTION("unknown user degrades to the session list") {
        // regression test for the nanochonk finding 2 fallback: if NSS does not know the user
        // (or is down) the check must keep behaving like the old session-only code, not crash
        // or return an empty list that would hide every group grant.
        // getAclGroupList() deduplicates (getgroups() can report the same GID repeatedly), so
        // compare against the deduplicated session list
        std::vector<std::string> dedup_session;
        for (const auto& g : session) {
            if (std::find(dedup_session.begin(), dedup_session.end(), g) == dedup_session.end())
                dedup_session.push_back(g);
        }
        REQUIRE(user::getAclGroupList("this_user_does_not_exist_9f3a") == dedup_session);
    }
}

TEST_CASE("user::getUserGroupList", "[user]") {
    SECTION("known user") {
        const std::vector<std::string> groups = user::getUserGroupList("root");
        REQUIRE_FALSE(groups.empty());
        // root's primary group is "root", so it must appear in the list
        REQUIRE(std::find(groups.begin(), groups.end(), "root") != groups.end());
    }

    SECTION("unknown user returns empty") { REQUIRE(user::getUserGroupList("this_user_does_not_exist_9f3a").empty()); }
}

TEST_CASE("user::getUidGid and user::getGid", "[user]") {
    uid_t uid = 0;
    gid_t gid = 0;
    REQUIRE(user::getUidGid("root", uid, gid));
    REQUIRE(uid == 0);
    REQUIRE(gid == 0);
    REQUIRE_FALSE(user::getUidGid("this_user_does_not_exist_9f3a", uid, gid));

    gid_t rgid = 99999;
    REQUIRE(user::getGid("root", rgid));
    REQUIRE(rgid == 0);
    REQUIRE_FALSE(user::getGid("this_group_does_not_exist_9f3a", rgid));
}

TEST_CASE("user NSS helpers are thread-safe under concurrent calls", "[user]") {
    const std::string me = user::getUsername();
    const std::string my_home = user::getUserhome();
    const std::string my_group = user::getGroupname();
    const std::string my_primary = user::getGroupname(me);
    const std::vector<std::string> my_groups = user::getUserGroupList(me);

    std::atomic<int> failures{0};
    std::vector<std::thread> threads;
    for (int t = 0; t < 8; ++t) {
        threads.emplace_back([&]() {
            for (int i = 0; i < 20; ++i) {
                if (user::getUsername() != me)
                    failures.fetch_add(1);
                if (user::getUserhome() != my_home)
                    failures.fetch_add(1);
                if (user::getUserhome("root").empty())
                    failures.fetch_add(1);
                if (user::getUserhome("this_user_does_not_exist_9f3a") != "")
                    failures.fetch_add(1);
                if (user::getGroupname() != my_group)
                    failures.fetch_add(1);
                if (user::getGroupname(me) != my_primary)
                    failures.fetch_add(1);
                if (!user::exists("root") || user::exists("this_user_does_not_exist_9f3a"))
                    failures.fetch_add(1);
                if (user::getUserGroupList(me) != my_groups)
                    failures.fetch_add(1);
                if (user::getGrouplist().empty())
                    failures.fetch_add(1);
                uid_t u = 0;
                gid_t g = 0;
                if (!user::getUidGid("root", u, g) || u != 0 || g != 0)
                    failures.fetch_add(1);
                if (!user::getGid("root", g) || g != 0)
                    failures.fetch_add(1);
            }
        });
    }
    for (auto& th : threads) {
        th.join();
    }
    REQUIRE(failures.load() == 0);
}
