#ifndef CONFIG_H
#define CONFIG_H

/*
 *  hpc-workspace-v2
 *
 *  config.h
 *
 * - deals with global configuration files
 *
 *  c++ version of workspace utility
 *  a workspace is a temporary directory created in behalf of a user with a limited lifetime.
 *
 *  (c) Holger Berger 2021,2023,2024,2025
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
#include <filesystem>
#include <map>
#include <string>
#include <sys/types.h>
#include <vector>

#include "db.h"
#include "ws.h"

using namespace std;
namespace cppfs = std::filesystem;

// little shortcut
using strings = std::vector<string>;

// global part of config
struct Global_config {
    string clustername;      // name of cluster for mails
    string smtphost;         // smtp host for sending mails
    string mail_from;        // sender for mails
    string defaultWorkspace; // workspace to use if several are allowed
    strings admins;          // people allowed to see all workspaces
    strings debugusers;      // users allowed to see debug output
    strings adminmail;       // mail addresses to alert in case of problems
    // NOTE: scalar members carry in-class initializers matching the documented defaults: the YAML
    // readers only assign keys that are present, so a missing optional key must not leave
    // indeterminate values behind (see SECREVIEW L10).
    int maxduration = 0;       // max duration user can choose, 0 = no global cap
    int durationdefault = 1;   // default duration
    int reminderdefault = 0;   // when to send a reminder, 0 no default reminder
    int maxextensions = 0;     // max extensions a user gets
    int maxuserworkspaces = 0; // max number of workspaces a user can create, 0 = no limit
    uid_t dbuid = 0;           // uid of DB user (0 = unset, rejected by validate())
    gid_t dbgid = 0;           // gid of DB user (0 = unset, rejected by validate())
    int deldirtimeout = 300;   // timeout for directory deletion in seconds
    string expirerlogpath;     // path where ws_expirer should place logfiles
    bool restorenosub = false; // if true, restore will not create subdirectories for workspaces
};

// config of filesystem
struct Filesystem_config {
    string name;           // name of filesystem
    string comment;        // some notice for the user about this filesystem
    strings spaces;        // prefix path in filesystem for workspaces
    string spaceselection; // method to select from spaces list: random (default), uid, gid
    string deletedPath;    // subdirectory to move deleted workspaces to, relative path
    string database;       // path to workspace db for this filesystem
    string version;        // version of the filesystems DB
    strings groupdefault;  // groups having this filesystem as default
    strings userdefault;   // users having this filesytem as default
    strings user_acl;      // if present, users have to match ACL, user or +user grant access, -user denies
    strings group_acl;     // if present, users have to match ACL
    long keeptime;         // max time in days to keep deleted workspace after expiration
    long releasekeeptime;  // max time in days to keep deleted workspace after release
    int maxduration;       // max duration a user can choose for this filesystem
    int maxextensions;     // max extensiones a user can do for this filesystem
    bool expirationmail;   // send a mail to the user when their workspace expires
    // migration helpers
    bool allocatable; // is this filesystem allocatable? (or read only?)
    bool extendable;  // is this filesystem extendable? (or read only?)
    bool restorable;  // can a workspace be restored into this filesystem?
};
// #include "UserConfig.h"

// global config, global settings + workspaces
class Config {

  private:
    // global settings
    Global_config global;

    // Filesystems
    std::map<string, Filesystem_config> filesystems; // list of workspace filesystems

    // validation helpers (false until validate() has run, e.g. the string ctor does not validate)
    bool isvalid = false;

  public:
    // read config from list of files or directories, in given order, stops after first existing file
    // (even if invalid!) but reads all fiels if a directory is given.
    Config(const std::vector<cppfs::path> filenames);
    // read config from string
    Config(const string configstring);

    // validate, public for tests, to be called after string constructor
    bool validate();

    // check if config is valid
    bool isValid() { return isvalid; };

    // check if user is an admin
    bool isAdmin(const string user) const;
    // check if user is in debugusers list
    bool isDebugUser(const string user) const;
    // get list of valid filesystems for user
    vector<string> validFilesystems(const string user, const vector<string> groups, const ws::intent intent) const;
    // check if given user can assess given filesystem with current config
    bool hasAccess(const string user, const std::vector<string> groups, const string filesystemm,
                   const ws::intent intent) const;
    // get list of all filesystems
    vector<string> Filesystems() const;

    // return DB handle of right version
    Database* openDB(const string fs) const;

    // get config of a filesystem
    Filesystem_config getFsConfig(const std::string filesystem) const;

    // return path to database for given filesystem
    string database(const string filesystem) const;
    // return path to deletedpath for given filesystem
    string deletedPath(const string filesystem) const;
    int reminderdefault() const { return global.reminderdefault; };
    int durationdefault() const { return global.durationdefault; };
    uid_t dbuid() const { return global.dbuid; };
    gid_t dbgid() const { return global.dbgid; };
    string clustername() const { return global.clustername; };
    int maxextensions() const { return global.maxextensions; };
    int maxduration() const { return global.maxduration; };
    string defaultworkspace() const { return global.defaultWorkspace; };
    int deldirtimeout() const { return global.deldirtimeout; };
    string mailfrom() const { return global.mail_from; };
    string smtphost() const { return global.smtphost; };
    vector<string> admins() const { return global.admins; };
    vector<string> adminmail() const { return global.adminmail; };
    string expirerlogpath() const { return global.expirerlogpath; };
    int maxuserworkspaces() const { return global.maxuserworkspaces; };
    bool restorenosub() const { return global.restorenosub; };

  private:
    // read config from YAML string
    void readYAML(string YAML);
};

// helper for std::find
// #define canFind(x, y) (std::find(x.begin(), x.end(), y) != x.end())
template <typename T1, typename T2> bool canFind(T1 x, T2 y) { return (std::find(x.begin(), x.end(), y) != x.end()); }

#endif
