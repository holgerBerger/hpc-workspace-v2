#define CATCH_CONFIG_MAIN
#include <catch2/catch_test_macros.hpp>

#include <atomic>
#include <filesystem>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "../src/PathWorkStealingQueue.hpp"

namespace fs = std::filesystem;

bool debugflag = false;
bool traceflag = false;
int debuglevel = 0;

TEST_CASE("PathWorkStealingQueue basic LIFO/FIFO semantics", "[ws_stat][queue]") {
    PathWorkStealingQueue<fs::path> q;
    REQUIRE(q.empty());
    REQUIRE(q.size() == 0);
    REQUIRE_FALSE(q.pop().has_value());
    REQUIRE_FALSE(q.steal().has_value());

    std::vector<fs::path> batch;
    REQUIRE(q.steal(batch, 16) == 0);

    q.push(fs::path("/tmp/a"));
    q.push(fs::path("/tmp/b"));
    q.push(fs::path("/tmp/c"));
    REQUIRE(q.size() == 3);

    // Owner pops from back (LIFO)
    auto p = q.pop();
    REQUIRE(p.has_value());
    REQUIRE(*p == "/tmp/c");

    // Thief steals from front (FIFO)
    auto s = q.steal();
    REQUIRE(s.has_value());
    REQUIRE(*s == "/tmp/a");

    auto p2 = q.pop();
    REQUIRE(p2.has_value());
    REQUIRE(*p2 == "/tmp/b");
    REQUIRE(q.empty());
}

TEST_CASE("PathWorkStealingQueue grows past 90% of old fixed capacity without blocking", "[ws_stat][queue]") {
    // Regression test for finding #10: pre-worker root push must not spin-deadlock on > 921 entries
    PathWorkStealingQueue<fs::path> q;
    constexpr int N = 3000;
    for (int i = 0; i < N; ++i) {
        q.push(fs::path("/tmp/dir_" + std::to_string(i)));
    }
    REQUIRE(q.size() == N);

    std::vector<int> seen(N, 0);
    std::vector<fs::path> batch;
    while (!q.empty()) {
        batch.clear();
        if (q.steal(batch, 16) > 0) {
            for (const auto& item : batch) {
                REQUIRE_FALSE(item.empty());
                int idx = std::stoi(item.filename().string().substr(4));
                seen.at(idx)++;
            }
        }
        if (auto item = q.pop()) {
            REQUIRE_FALSE(item->empty());
            int idx = std::stoi(item->filename().string().substr(4));
            seen.at(idx)++;
        }
    }
    for (int i = 0; i < N; ++i) {
        REQUIRE(seen[i] == 1);
    }
}

TEST_CASE("PathWorkStealingQueue concurrent owner pop and batch steal conservation", "[ws_stat][queue]") {
    // Regression test for finding #6: repeated interleavings of owner push/pop with multiple
    // batch-stealing thieves must consume every item exactly once with no empty/moved-from paths.
    constexpr int ROUNDS = 40;
    constexpr int ITEMS_PER_ROUND = 500;
    constexpr int NUM_THIEVES = 4;

    for (int round = 0; round < ROUNDS; ++round) {
        PathWorkStealingQueue<fs::path> q;
        std::vector<int> counts(ITEMS_PER_ROUND, 0);
        std::mutex counts_mtx;
        std::atomic<bool> owner_done{false};
        std::atomic<int> empty_paths{0};

        auto record = [&](const fs::path& p) {
            if (p.empty()) {
                empty_paths.fetch_add(1, std::memory_order_relaxed);
                return;
            }
            int idx = std::stoi(p.filename().string().substr(5));
            std::lock_guard<std::mutex> lock(counts_mtx);
            counts.at(idx)++;
        };

        // Pre-seed a few items so thieves immediately contend with owner pop() at small queue sizes
        // (historically triggering top_ > bottom_ corruption in batch steal)
        int next_push = 0;
        for (; next_push < 8; ++next_push) {
            q.push(fs::path("/ws/item_" + std::to_string(next_push)));
        }

        std::vector<std::thread> thieves;
        for (int t = 0; t < NUM_THIEVES; ++t) {
            thieves.emplace_back([&, t]() {
                std::vector<fs::path> stolen;
                while (true) {
                    stolen.clear();
                    std::size_t got = (t % 2 == 0) ? q.steal(stolen, 16) : 0;
                    if (got > 0) {
                        for (const auto& item : stolen) {
                            record(item);
                        }
                        continue;
                    }
                    if (auto one = q.steal()) {
                        record(*one);
                        continue;
                    }
                    if (owner_done.load(std::memory_order_acquire) && q.empty()) {
                        break;
                    }
                    std::this_thread::yield();
                }
            });
        }

        // Owner alternates bursts of pushes and pops to maximize pop-vs-batch-steal races
        while (next_push < ITEMS_PER_ROUND) {
            for (int k = 0; k < 5 && next_push < ITEMS_PER_ROUND; ++k, ++next_push) {
                q.push(fs::path("/ws/item_" + std::to_string(next_push)));
            }
            for (int k = 0; k < 4; ++k) {
                if (auto item = q.pop()) {
                    record(*item);
                }
            }
        }
        while (auto item = q.pop()) {
            record(*item);
        }
        owner_done.store(true, std::memory_order_release);

        for (auto& th : thieves) {
            th.join();
        }

        REQUIRE(empty_paths.load() == 0);
        for (int i = 0; i < ITEMS_PER_ROUND; ++i) {
            REQUIRE(counts[i] == 1);
        }
    }
}
