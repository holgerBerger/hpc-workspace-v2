/*
 *  hpc-workspace-v2
 *
 *  user.cpp
 *
 *  - some helpers to deal with user information
 *
 *  c++ version of workspace utility
 *  a workspace is a temporary directory created in behalf of a user with a limited lifetime.
 *
 *  (c) Holger Berger 2021,2023,2024,2025
 *  (c) Christoph Niethammer 2024,2026
 *
 *  hpc-workspace-v2 is based on workspace by Holger Berger, Thomas Beisel and Martin Hecht
 *
 *  hpc-workspace-v2 is free software: you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation, either version 3 of the License, or
 *  (at your option) any later version.
 *
 *  hpc-workspace-v2 is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with workspace-ng  If not, see <http://www.gnu.org/licenses/>.
 *
 */

#include <algorithm>
#include <cerrno>
#include <cstdlib>
#include <grp.h>
#include <pwd.h>
#include <set>
#include <string>
#include <sys/types.h>
#include <unistd.h>
#include <vector>

#include "user.h"

#include "fmt/base.h"   // IWYU pragma: keep
#include "fmt/ranges.h" // IWYU pragma: keep

#include "spdlog/spdlog.h"

extern bool traceflag;
extern bool debugflag;
extern int debuglevel;

namespace {

size_t initialBufferSize(int sysconf_name) {
    long sz = sysconf(sysconf_name);
    return (sz > 0) ? static_cast<size_t>(sz) : 1024;
}

template <typename EntryT, typename Fn>
bool lookupReentrant(int sysconf_name, EntryT& entry, std::vector<char>& buf, Fn&& fn) {
    buf.resize(initialBufferSize(sysconf_name));
    constexpr size_t kMaxBuf = 1024 * 1024; // 1 MiB ceiling against runaway NSS responses
    while (true) {
        EntryT* result = nullptr;
        int rc = fn(&entry, buf.data(), buf.size(), &result);
        if (rc == 0) {
            return result != nullptr;
        }
        if (rc == ERANGE && buf.size() < kMaxBuf) {
            buf.resize(buf.size() * 2);
            continue;
        }
        if (rc == EINTR) {
            continue;
        }
        return false;
    }
}

bool getPasswdByUid(uid_t uid, struct passwd& pwd, std::vector<char>& buf) {
    return lookupReentrant(_SC_GETPW_R_SIZE_MAX, pwd, buf, [&](struct passwd* p, char* b, size_t n, struct passwd** r) {
        return getpwuid_r(uid, p, b, n, r);
    });
}

bool getPasswdByName(const char* name, struct passwd& pwd, std::vector<char>& buf) {
    return lookupReentrant(_SC_GETPW_R_SIZE_MAX, pwd, buf, [&](struct passwd* p, char* b, size_t n, struct passwd** r) {
        return getpwnam_r(name, p, b, n, r);
    });
}

bool getGroupByGid(gid_t gid, struct group& grp, std::vector<char>& buf) {
    return lookupReentrant(_SC_GETGR_R_SIZE_MAX, grp, buf, [&](struct group* g, char* b, size_t n, struct group** r) {
        return getgrgid_r(gid, g, b, n, r);
    });
}

bool getGroupByName(const char* name, struct group& grp, std::vector<char>& buf) {
    return lookupReentrant(_SC_GETGR_R_SIZE_MAX, grp, buf, [&](struct group* g, char* b, size_t n, struct group** r) {
        return getgrnam_r(name, g, b, n, r);
    });
}

} // namespace

namespace user {

// exists returns true if the given username exists in the system's passwd database
// FIXME: this is expensive, as it calls getpwnam_r for each username, could cache results
bool exists(const std::string& username) {
    struct passwd pwd{};
    std::vector<char> buf;
    return getPasswdByName(username.c_str(), pwd, buf);
}

// get current username via real user id and passwd
std::string getUsername() {
    struct passwd pwd{};
    std::vector<char> buf;
    const uid_t uid = getuid();
    if (!getPasswdByUid(uid, pwd, buf)) {
        spdlog::error("could not resolve passwd entry for uid {}", uid);
        std::abort();
    }
    return std::string(pwd.pw_name);
}

// get home of current user via real user id and pwassd
// we have this to avoid $HOME
std::string getUserhome() {
    struct passwd pwd{};
    std::vector<char> buf;
    const uid_t uid = getuid();
    if (!getPasswdByUid(uid, pwd, buf)) {
        spdlog::error("could not resolve passwd entry for uid {}", uid);
        std::abort();
    }
    return std::string(pwd.pw_dir);
}

// get home of provided user via real user id and pwassd
// we have this to avoid $HOME
// returns "" if the user does not exist (e.g. deleted account with expiring workspaces),
// must not abort: called by ws_expirer with names taken from user-owned DB entries
std::string getUserhome(const std::string& username) {
    struct passwd pwd{};
    std::vector<char> buf;
    if (!getPasswdByName(username.c_str(), pwd, buf)) {
        if (debugflag)
            spdlog::debug("user {} not found in passwd database", username);
        return "";
    }
    return std::string(pwd.pw_dir);
}

// see if we are root
// return true if current user is root, false otherwise
bool isRoot() {
    // uid is uid of caller, not 0 for setuid(root)
    return getuid() == 0;
}

// check if this process is not setuid
bool isnotSetuid() { return getuid() == geteuid(); }

// check if this process is setuid
bool isSetuid() { return getuid() != geteuid(); }

// get name of effective group
std::string getGroupname() {
    struct group grp{};
    std::vector<char> buf;
    const gid_t gid = getegid();
    if (!getGroupByGid(gid, grp, buf)) {
        spdlog::error("could not resolve group entry for gid {}", gid);
        std::abort();
    }
    return std::string(grp.gr_name);
}

// get name of the primary group of a given user via passwd and group database
std::string getGroupname(const std::string& username) {
    struct passwd pwd{};
    std::vector<char> pwbuf;
    if (!getPasswdByName(username.c_str(), pwd, pwbuf))
        return "";
    struct group grp{};
    std::vector<char> grbuf;
    if (!getGroupByGid(pwd.pw_gid, grp, grbuf))
        return "";
    return std::string(grp.gr_name);
}

bool getUidGid(const std::string& username, uid_t& uid, gid_t& gid) {
    struct passwd pwd{};
    std::vector<char> buf;
    if (!getPasswdByName(username.c_str(), pwd, buf))
        return false;
    uid = pwd.pw_uid;
    gid = pwd.pw_gid;
    return true;
}

bool getGid(const std::string& groupname, gid_t& gid) {
    struct group grp{};
    std::vector<char> buf;
    if (!getGroupByName(groupname.c_str(), grp, buf))
        return false;
    gid = grp.gr_gid;
    return true;
}

// get list of group names of current process
std::vector<std::string> getGrouplist() {
    if (traceflag)
        spdlog::trace("getGroupList()");
    std::vector<std::string> grplist;

    // find first size and get list
    int size = getgroups(0, nullptr);

    if (size < 0) {
        spdlog::error("error in getgroups()!");
        return grplist;
    }

    std::vector<gid_t> gids(static_cast<size_t>(size));
    int ret = (size > 0) ? getgroups(size, gids.data()) : 0;
    if (ret < 0) {
        spdlog::error("error in getgroups()!");
        return grplist;
    }

    struct group grp{};
    std::vector<char> buf;
    for (int i = 0; i < ret; i++) {
        // getGroupByGid can return false, happens e.g. with PBSPro which assigns a group to a
        // process that does not exist in NSS
        if (!getGroupByGid(gids[static_cast<size_t>(i)], grp, buf)) {
            continue;
        }
        grplist.push_back(std::string(grp.gr_name));
    }

    // POSIX leaves it unspecified whether getgroups() includes the effective GID (Linux
    // currently does, the kernel appends it in set_group_info()), and tools in SUID mode can
    // desync egid from the supplementary list via setegid() without setgroups().  A group
    // missing from this list makes its configuration ACL entry invisible to Config::hasAccess,
    // so add the effective group defensively.
    if (getGroupByGid(getegid(), grp, buf)) {
        const std::string eg_name(grp.gr_name);
        if (std::find(grplist.begin(), grplist.end(), eg_name) == grplist.end()) {
            grplist.push_back(eg_name);
        }
    }

    if (debugflag && debuglevel > 0)
        spdlog::debug("groups={}", grplist);

    return grplist;
}

// return a list of groupnames for a given user
std::vector<std::string> getUserGroupList(const std::string& username) {
    std::vector<std::string> groupList;
    struct passwd pwd{};
    std::vector<char> pwbuf;

    // Get user information by username
    if (!getPasswdByName(username.c_str(), pwd, pwbuf)) {
        if (debugflag && debuglevel > 0)
            spdlog::debug("user {} not found.", username);
        return groupList; // Return empty vector
    }

    // Get primary group name
    struct group grp{};
    std::vector<char> grbuf;
    if (getGroupByGid(pwd.pw_gid, grp, grbuf)) {
        groupList.push_back(grp.gr_name);
    } else {
        spdlog::warn("could not get primary group name for GID {}", pwd.pw_gid);
    }

    // Get supplementary groups
    // getgrouplist needs a buffer for gids. We'll start with a reasonable size
    // and resize if needed.
    int ngroups = 10; // Initial guess for number of groups
    std::vector<gid_t> gids(ngroups);

    int result = getgrouplist(username.c_str(), pwd.pw_gid, gids.data(), &ngroups);

    if (result == -1) {
        // Buffer was too small. ngroups now contains the required size.
        gids.resize(ngroups);
        result = getgrouplist(username.c_str(), pwd.pw_gid, gids.data(), &ngroups);
    }

    if (result == -1) {
        spdlog::warn("getgrouplist failed for user {}", username);
        return groupList; // Return what we have so far (primary group, if any)
    }

    // Use a set to store unique group names, as getgrouplist might return
    // the primary group name again.
    std::set<std::string> uniqueGroupNames;
    if (!groupList.empty()) { // Add primary group if it was successfully found
        uniqueGroupNames.insert(groupList[0]);
    }

    for (int i = 0; i < ngroups; ++i) {
        if (getGroupByGid(gids[i], grp, grbuf)) {
            uniqueGroupNames.insert(grp.gr_name);
        } else {
            spdlog::warn("could not get group name for GID {}", gids[i]);
        }
    }

    // Convert set back to vector
    groupList.assign(uniqueGroupNames.begin(), uniqueGroupNames.end());

    return groupList;
}

// group list for configuration ACL evaluation:
// union of the process' session groups and the current NSS memberships of the given (real,
// calling) user.  Config::hasAccess() only sees the groups it is handed, so a membership that
// exists in the group database but not in the (stale or reduced) session token - a group added
// after login, a container or batch-job process with a shrunken credential set, or a getgrgid()
// failure in getGrouplist() - would make its ACL entry, deny rules included, invisible and the
// check fail open.  The union closes that: denies apply as soon as NSS knows the membership.
// Grants from NSS-only groups are safe: the tools create group workspaces with CAP_CHOWN/SUID,
// and a POSIX ACL entry on a workspace does not require the beneficiary to carry the group in
// its current token.  If the user is unknown or NSS is down, getUserGroupList() returns empty
// and behavior degrades to the session list alone (today's behavior).
// unittest: yes
std::vector<std::string> getAclGroupList(const std::string& username) {
    if (traceflag)
        spdlog::trace("getAclGroupList({})", username);

    // deduplicate: getgroups() may report the same GID repeatedly (seen on containers whose
    // runtime passes duplicate entries), and getGrouplist()/getUserGroupList() overlap anyway
    std::vector<std::string> groups;
    for (const auto& g : getGrouplist()) {
        if (std::find(groups.begin(), groups.end(), g) == groups.end())
            groups.push_back(g);
    }
    for (const auto& g : getUserGroupList(username)) {
        if (std::find(groups.begin(), groups.end(), g) == groups.end())
            groups.push_back(g);
    }
    return groups;
}

} // namespace user
