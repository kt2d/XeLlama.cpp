// [TAG_P006_CENSUS] packet-006 S6-02 microbench (D3: measured copy bandwidth + launch floor per device).
// Standalone SYCL tool: no llama/ggml linkage. Build with p006_census/build_microbench.sh (JIT,
// matching the production build mode). Run on the campaign rig only (it opens a GPU queue):
//   ./microbench_sycl > microbench-<bin>.tsv
//
// What it measures per enumerated GPU (sorted by name so gpu_local_idx is stable across runs;
// join rows to the census TSV by device_name == dev_phys):
//   launch_floor_q    ns/op floor of small (128 B) device->device copies queued back to back
//                     with a single wait: the dispatch/launch lower bound the D3 ceiling uses
//                     for "copy nodes x launch floor".
//   launch_floor_sync same copies, but wait per op: the per-copy cost when the pipeline cannot
//                     amortize (median of 101, first 10 dropped).
//   copy_pipe         steady-state bandwidth: 32 copies queued between waits (median of 5 batches).
//   copy_sync         bandwidth including the per-op wait: median of 15 copy+wait iterations.
//
// Output: TSV on stdout (one header line, then rows). Progress goes to stderr. Exit 0 on success,
// 2 when no GPU is visible (run it only inside a released GPU window; the census guards decide that,
// not this tool).
//
// D3 arithmetic uses copy_pipe as the bandwidth term (copy bytes / measured bandwidth) and
// launch_floor_q as the per-node term; launch_floor_sync bounds a pessimistic per-node cost.
// The values are a conservative envelope on purpose: the census does not predict batching wins.

#include <sycl/sycl.hpp>

#include <algorithm>
#include <chrono>
#include <cinttypes>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

static long long now_ns() {
    return std::chrono::duration_cast<std::chrono::nanoseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

// median of ascending-sorted vector
static double median(std::vector<double> v) {
    std::sort(v.begin(), v.end());
    const size_t n = v.size();
    if (n == 0) {
        return 0.0;
    }
    return n % 2 ? v[n / 2] : 0.5 * (v[n / 2 - 1] + v[n / 2]);
}

struct row {
    std::string dev;
    const char *test;
    uint64_t size;
    uint64_t iters;
    double ns_per_iter;
    double gb_per_s;
};

int main() {
    std::vector<sycl::device> devs;
    try {
        devs = sycl::device::get_devices(sycl::info::device_type::gpu);
    } catch (const sycl::exception &e) {
        std::fprintf(stderr, "microbench: device enumeration failed: %s\n", e.what());
        return 2;
    }
    if (devs.empty()) {
        std::fprintf(stderr, "microbench: no GPU device visible\n");
        return 2;
    }
    // stable order across runs and processes: sort by name (B60/A770 names differ)
    std::sort(devs.begin(), devs.end(), [](const sycl::device &a, const sycl::device &b) {
        return a.get_info<sycl::info::device::name>() < b.get_info<sycl::info::device::name>();
    });

    std::printf("gpu_local_idx\tdevice_name\ttest\tsize_bytes\titers\tmedian_ns_per_iter\tgb_per_s\n");
    std::fflush(stdout);

    const uint64_t sizes[] = { 4096ULL,    65536ULL,    262144ULL,    1048576ULL,   4194304ULL,
                               16777216ULL, 67108864ULL, 134217728ULL, 268435456ULL };

    for (size_t di = 0; di < devs.size(); ++di) {
        try {
            sycl::device &dev = devs[di];
            const std::string name = dev.get_info<sycl::info::device::name>();
            sycl::context ctx(dev);
            sycl::queue q(ctx, dev);

            std::fprintf(stderr, "microbench: gpu_local_idx=%zu dev=%s\n", di, name.c_str());

            // ---- launch floor with a tiny copy ----
            {
                constexpr uint64_t tiny = 128;
                char *a = (char *) sycl::malloc_device(tiny, q);
                char *b = (char *) sycl::malloc_device(tiny, q);
                if (a == nullptr || b == nullptr) {
                    std::fprintf(stderr, "microbench: tiny alloc failed on %s, skipping floor\n", name.c_str());
                } else {
                    q.memset(a, 0, tiny);
                    q.wait();
                    for (int w = 0; w < 100; ++w) { q.memcpy(b, a, tiny); }
                    q.wait();
                    { // queued back-to-back, one wait
                        const long long t0 = now_ns();
                        for (int i = 0; i < 20000; ++i) { q.memcpy(b, a, tiny); }
                        q.wait();
                        const long long t1 = now_ns();
                        const double ns = double(t1 - t0) / 20000.0;
                        std::printf("%zu\t%s\tlaunch_floor_q\t%llu\t%u\t%.1f\t%.3f\n", di, name.c_str(),
                                    (unsigned long long) tiny, 20000u, ns,
                                    tiny / ns); // gb_per_s is meaningless for a launch floor; bytes/ns for re-derivation
                        std::fflush(stdout);
                    }
                    { // one-op-per-wait
                        std::vector<double> samples;
                        for (int i = 0; i < 111; ++i) {
                            const long long t0 = now_ns();
                            q.memcpy(b, a, tiny);
                            q.wait();
                            const long long t1 = now_ns();
                            if (i >= 10) {
                                samples.push_back(double(t1 - t0));
                            }
                        }
                        const double ns = median(samples);
                        std::printf("%zu\t%s\tlaunch_floor_sync\t%llu\t%zu\t%.1f\t%.3f\n", di, name.c_str(),
                                    (unsigned long long) tiny, samples.size(), ns, tiny / ns);
                        std::fflush(stdout);
                    }
                    sycl::free(a, q);
                    sycl::free(b, q);
                }
            }

            // ---- bandwidth sweep ----
            for (const uint64_t sz : sizes) {
                char *a = (char *) sycl::malloc_device(sz, q);
                if (a == nullptr) {
                    std::fprintf(stderr, "microbench: %s: alloc %llu failed, skipping larger sizes\n", name.c_str(),
                                 (unsigned long long) sz);
                    break;
                }
                char *b = (char *) sycl::malloc_device(sz, q);
                if (b == nullptr) {
                    sycl::free(a, q);
                    std::fprintf(stderr, "microbench: %s: alloc #2 %llu failed, skipping larger sizes\n", name.c_str(),
                                 (unsigned long long) sz);
                    break;
                }
                q.memset(a, 0, sz);
                q.wait();

                // pipelined: 32 copies between waits, median of 5 batches
                for (int w = 0; w < 3; ++w) {
                    for (int k = 0; k < 8; ++k) { q.memcpy(b, a, sz); }
                    q.wait();
                }
                std::vector<double> pipe;
                for (int batch = 0; batch < 5; ++batch) {
                    const long long t0 = now_ns();
                    for (int k = 0; k < 32; ++k) { q.memcpy(b, a, sz); }
                    q.wait();
                    const long long t1 = now_ns();
                    pipe.push_back(double(t1 - t0) / 32.0);
                }
                {
                    const double ns = median(pipe);
                    std::printf("%zu\t%s\tcopy_pipe\t%llu\t%zu\t%.1f\t%.3f\n", di, name.c_str(), (unsigned long long) sz,
                                pipe.size(), ns, ns > 0 ? (double) sz / ns : 0.0);
                    std::fflush(stdout);
                }

                // synced: per copy+wait, median of 15 after 3 warmups
                std::vector<double> sync_samples;
                for (int i = 0; i < 18; ++i) {
                    const long long t0 = now_ns();
                    q.memcpy(b, a, sz);
                    q.wait();
                    const long long t1 = now_ns();
                    if (i >= 3) {
                        sync_samples.push_back(double(t1 - t0));
                    }
                }
                {
                    const double ns = median(sync_samples);
                    std::printf("%zu\t%s\tcopy_sync\t%llu\t%zu\t%.1f\t%.3f\n", di, name.c_str(), (unsigned long long) sz,
                                sync_samples.size(), ns, ns > 0 ? (double) sz / ns : 0.0);
                    std::fflush(stdout);
                }

                sycl::free(a, q);
                sycl::free(b, q);
            }
        } catch (const sycl::exception &e) {
            std::fprintf(stderr, "microbench: gpu_local_idx=%zu failed: %s\n", di, e.what());
        }
    }
    return 0;
}
