#ifndef PATH_WORK_STEALING_QUEUE_HPP
#define PATH_WORK_STEALING_QUEUE_HPP

/*
 *  hpc-workspace-v2
 *
 *  PathWorkStealingQueue
 *
 *  - helper class for work stealing queue for ws_stat
 *
 *  c++ version of workspace utility
 *  a workspace is a temporary directory created in behalf of a user with a limited lifetime.
 *
 *  (c) Holger Berger 2026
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
#include <cstddef>
#include <deque>
#include <filesystem>
#include <mutex>
#include <optional>
#include <utility>
#include <vector>

/**
 * @class PathWorkStealingQueue
 * @brief Thread-safe, dynamically growing work-stealing deque for movable types (default: std::filesystem::path)
 *
 * Uses per-queue mutex protection over a std::deque:
 * - Owner pushes/pops at the back (LIFO for cache locality)
 * - Thieves steal from the front (FIFO, single or batch)
 * - Grows dynamically with no fixed-capacity spin-wait, preventing pre-worker or wide-directory deadlocks
 */
template <typename T = std::filesystem::path> class PathWorkStealingQueue {
    mutable std::mutex mtx_;
    std::deque<T> queue_;

  public:
    explicit PathWorkStealingQueue(std::size_t /*capacity_hint*/ = 0) {}
    ~PathWorkStealingQueue() = default;

    // Prevent copying and moving
    PathWorkStealingQueue(const PathWorkStealingQueue&) = delete;
    PathWorkStealingQueue& operator=(const PathWorkStealingQueue&) = delete;
    PathWorkStealingQueue(PathWorkStealingQueue&&) = delete;
    PathWorkStealingQueue& operator=(PathWorkStealingQueue&&) = delete;

    /**
     * @brief Push an item onto the back of the queue (owner)
     */
    void push(T&& item) {
        std::lock_guard<std::mutex> lock(mtx_);
        queue_.push_back(std::move(item));
    }

    void push(const T& item) {
        std::lock_guard<std::mutex> lock(mtx_);
        queue_.push_back(item);
    }

    /**
     * @brief Pop an item from the back of the queue (owner)
     *
     * @return std::optional<T> The popped item, or nullopt if empty
     */
    std::optional<T> pop() {
        std::lock_guard<std::mutex> lock(mtx_);
        if (queue_.empty()) {
            return std::nullopt;
        }
        T item = std::move(queue_.back());
        queue_.pop_back();
        return item;
    }

    /**
     * @brief Steal one item from the front of the queue (any thread)
     *
     * @return std::optional<T> The stolen item, or nullopt if empty
     */
    std::optional<T> steal() {
        std::lock_guard<std::mutex> lock(mtx_);
        if (queue_.empty()) {
            return std::nullopt;
        }
        T item = std::move(queue_.front());
        queue_.pop_front();
        return item;
    }

    /**
     * @brief Steal multiple items from the front of the queue (any thread)
     *
     * @param out_items Vector to append stolen items to
     * @param max_steal Maximum number of items to steal (default: 16)
     * @return size_t Number of items actually stolen
     */
    std::size_t steal(std::vector<T>& out_items, std::size_t max_steal = 16) {
        if (max_steal == 0) {
            return 0;
        }
        std::lock_guard<std::mutex> lock(mtx_);
        if (queue_.empty()) {
            return 0;
        }
        std::size_t n = std::max<std::size_t>(1, queue_.size() / 2);
        if (n > max_steal) {
            n = max_steal;
        }
        for (std::size_t i = 0; i < n; ++i) {
            out_items.push_back(std::move(queue_.front()));
            queue_.pop_front();
        }
        return n;
    }

    bool empty() const {
        std::lock_guard<std::mutex> lock(mtx_);
        return queue_.empty();
    }

    std::size_t size() const {
        std::lock_guard<std::mutex> lock(mtx_);
        return queue_.size();
    }
};

#endif
