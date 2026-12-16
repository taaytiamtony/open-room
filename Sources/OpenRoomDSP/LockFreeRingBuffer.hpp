#pragma once

#include <atomic>
#include <array>
#include <cstddef>
#include <cstdint>
#include <type_traits>

namespace openroom {

// Wait-free Single-Producer / Single-Consumer (SPSC) Ring Buffer.
// Capacity must be a power of two. Strictly real-time safe (no allocations, no locks).
template <typename T, std::size_t Capacity>
class LockFreeRingBuffer {
    static_assert((Capacity & (Capacity - 1)) == 0, "Capacity must be a power of two");
    static_assert(std::is_trivially_copyable_v<T>, "T must be trivially copyable");

public:
    LockFreeRingBuffer() noexcept : writeIndex_(0), readIndex_(0) {}

    bool push(const T& item) noexcept {
        const std::size_t write = writeIndex_.load(std::memory_order_relaxed);
        const std::size_t next = (write + 1) & kMask;
        if (next == readIndex_.load(std::memory_order_acquire)) {
            return false; // Full
        }
        buffer_[write] = item;
        writeIndex_.store(next, std::memory_order_release);
        return true;
    }

    // Overwriting push for visual telemetry (oscilloscope) where latest data wins.
    void pushLossy(const T& item) noexcept {
        const std::size_t write = writeIndex_.load(std::memory_order_relaxed);
        const std::size_t next = (write + 1) & kMask;
        if (next == readIndex_.load(std::memory_order_acquire)) {
            // Drop sample rather than blocking audio thread
            return;
        }
        buffer_[write] = item;
        writeIndex_.store(next, std::memory_order_release);
    }

    bool pop(T& out) noexcept {
        const std::size_t read = readIndex_.load(std::memory_order_relaxed);
        if (read == writeIndex_.load(std::memory_order_acquire)) {
            return false; // Empty
        }
        out = buffer_[read];
        readIndex_.store((read + 1) & kMask, std::memory_order_release);
        return true;
    }

    std::size_t popBatch(T* dest, std::size_t maxCount) noexcept {
        std::size_t count = 0;
        while (count < maxCount && pop(dest[count])) {
            ++count;
        }
        return count;
    }

    std::size_t availableToRead() const noexcept {
        const std::size_t write = writeIndex_.load(std::memory_order_acquire);
        const std::size_t read = readIndex_.load(std::memory_order_relaxed);
        return (write - read) & kMask;
    }

    void reset() noexcept {
        readIndex_.store(writeIndex_.load(std::memory_order_acquire), std::memory_order_release);
    }

private:
    static constexpr std::size_t kMask = Capacity - 1;
    alignas(64) std::atomic<std::size_t> writeIndex_;
    alignas(64) std::atomic<std::size_t> readIndex_;
    std::array<T, Capacity> buffer_{};
};

} // namespace openroom
