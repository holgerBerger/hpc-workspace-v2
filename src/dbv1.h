#ifndef DBV1_H
#define DBV1_H

/*
 *  hpc-workspace-v2
 *
 *  dbv1.h
 *
 *  - interface to v1 format database
 *    this is the DB format as written from legacy workspace++
 *
 *  c++ version of workspace utility
 *  a workspace is a temporary directory created in behalf of a user with a limited lifetime.
 *
 *  (c) Holger Berger 2021,2023,2024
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

#include <string>
#include <vector>

#include "config.h"
#include "db.h"
// #include "caps.h"

class FilesystemDBV1;

// dbentry
//  struct or assoc array?
//  if struct we might need a version field
//  assoc would be very flexible and match the YAML model well, easy to extend
//  and would carry unknown fields simply over. mix may be?
class DBEntryV1 : public DBEntry {
  private:
    // pointer to DB containing this entry (to get access to config)
    FilesystemDBV1* parent_db;

    // information of external format
    int dbversion;   // version
    string id;       // ID of this workspace
    string username; // owner username, from `user` field; empty for legacy entries without it

    // main components of external format
    string filesystem; // location   // FIXME: is this used anywhere?
    string workspace;  // directory path
    long creation;     // epoch time of creation
    long expiration;   // epoch time of expiration, set when allocating
    long released;     // epoch time of manual release
    long expired;      // epoch time when expirer actually expired this file
    long reminder;     // epoch time of reminder to be sent out
    int extensions;    // extensions, counting down
    // internal flag, here to avoid order warnings, does not end in DB
    bool groupflag;     // flag to mark group workspaces
    string group;       // group for whom it is visible
    string mailaddress; // address for reminder email
    string comment;     // some user defined comment
    string acctcode;    // account code for billing, for v1 compatibility only
    string dbfilepath;  // if read from DB, this is the location to write to
    // state saved by release()/expire() for rollback when moving the workspace dir fails
    long rollback_released = 0;
    long rollback_expired = 0;
    string rollback_dbfilepath;

  public:
    // simple constructor to read from file
    DBEntryV1(FilesystemDBV1* pdb) : parent_db(pdb) {};
    // constructor to make new entry to write out
    DBEntryV1(FilesystemDBV1* pdb, const WsID _id, const string _username, const string _workspace,
              const long _creation, const long _expiration, const long _reminder, const int _extensions,
              const bool _groupflag, const string _group, const string _mailaddress, const string _comment);

    // read yaml entry from string
    void readFromString(std::string str);
    // read yaml entry from file
    void readFromFile(const WsID id, const string filesystem, const string filename);

    // use extension and write back file
    void useExtension(const long expiration, const string mail, const int reminder, const string comment);
    // change expiration time
    void setExpiration(const time_t timestamp);
    // change expired time
    void setExpired(const time_t timestamp);
    // collision free ID for an entry in the deleted area, see db.h
    WsID expiredIdFor(const time_t boundary, const std::set<WsID>& reserved) const;
    // rename DB entry and workspace directory in the deleted area, see db.h
    void renameAsExpired(const WsID& new_id);
    // change release date (mark as released and not expired) and write updated entry and move entry
    void release(time_t& timestamp) override;
    // roll back release(), see db.h
    void unrelease() override;
    // set expired (not released) can be called by root only
    std::string expire(const std::string timestamp) override;
    // roll back expire(), see db.h
    void unexpire() override;
    // write entry to DB after update (read with readEntry) or creation
    void writeEntry(const bool calledasroot = false);
    // remove entry from DB
    void remove();

    long getRemaining() const;
    int getExtension() const;
    string getMailaddress() const;
    string getComment() const;
    string getId() const;
    string getUsername() const;
    // owner authorization, see db.h
    bool belongsTo(const string& user) const;
    long getCreation() const;
    string getWSPath() const;
    long getExpiration() const;
    long getReleaseTime() const;
    long getExpired() const;
    string getFilesystem() const;
    long getReminder() const;
    string getGroup() const;
    void setGroup(const string& group);

    // return config of parent DB
    const Config* getConfig() const;
};

// implementation of V1 DB format from workspace++
class FilesystemDBV1 : public Database {
  private:
    const Config* config;
    string fs;

  public:
    FilesystemDBV1(const Config* config_, const string fs_) : config(config_), fs(fs_) {};

    // create new DB entry
    void createEntry(const WsID id, const string username, const string workspace, const long creation,
                     const long expiration, const long reminder, const int extensions, const bool groupflag,
                     const string group, const string mailaddress, const string comment);

    // read entry
    std::unique_ptr<DBEntry> readEntry(const WsID id, const bool deleted);

    // delete entry
    void deleteEntry(const string wsid, const bool deleted);

    // return list of identifiers of DB entries matching pattern from filesystem or all valid filesystems
    //  does not check if request for "deleted" is valid, has to be done on caller side
    //  throws IO exceptions in case of access problems
    //  filter_owner drops entries not owned by <user> after glob matching, see db.h
    std::vector<WsID> matchPattern(const string pattern, const string user, const vector<string> groups,
                                   const bool deleted, const bool groupworkspaces, const bool filter_owner = false);

    // create workspace directory according to rules of this DB
    // and return the name
    std::string createWorkspace(const string name, const string user_option, const bool groupflag, const bool writable,
                                const string groupname);

    // access to config
    const Config* getconfig() const { return config; }

    // access to fs
    std::string getfs() { return fs; }
};

#endif
