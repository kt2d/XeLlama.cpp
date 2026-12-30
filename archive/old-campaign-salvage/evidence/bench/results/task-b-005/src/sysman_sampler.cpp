// TASK-B-005 / Gate B — S3 sysman sampler (host-clocked poller).
// Out-of-tree measurement instrument (no llama/ggml linkage). Uses Level Zero
// sysman engine activity counters (zesEngineGetActivity: monotonic activeTime)
// + memory state (zesMemoryGetState, the 004-proven face). ZES_ENABLE_SYSMAN=1
// is mandatory (hard-fail design, same as xellama/device/hosts.cpp).
//
// Output: CSV lines to stdout:
//   S,<mono_ns>,<dev>,<group_enum>,<active_time_ns>,<counter_ts_ns>
//   M,<mono_ns>,<dev>,<mem_free_B>,<mem_physical_B>
//   H,... header lines (enumeration, poll stats); E,... end stats (rusage).
//
// Build: icpx -O2 sysman_sampler.cpp -I/usr/include/level_zero -lze_loader -o sysman_sampler
#include <zes_api.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <string>
#include <vector>
#include <sys/resource.h>
#include <unistd.h>

static long long mono_ns() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long) ts.tv_sec * 1000000000LL + ts.tv_nsec;
}
static long long thread_cpu_ns() {
    struct timespec ts;
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts);
    return (long long) ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

struct Eng {
    zes_engine_handle_t h;
    zes_engine_group_t  type;
};
struct Dev {
    zes_device_handle_t       h;
    std::string               name;
    std::vector<Eng>          engs;
    zes_mem_handle_t          mem = nullptr;
    uint64_t                  phys = 0;
};

static void die(const char * m, ze_result_t r) {
    fprintf(stderr, "FATAL: %s (zes_result=%d)\n", m, (int) r);
    exit(2);
}

int main(int argc, char ** argv) {
    long interval_ms = 50;
    double seconds   = 0; // 0 => run until SIGTERM (interval ignored: 0 means stop-on-signal)
    bool     stop_at_wall = false;
    double max_lifetime  = 0;         // --max-lifetime S: self-exit after S s (root long-runner)
    const char * state_file = nullptr; // --state-file F: "ON"=sample, "OFF"=idle, "EXIT"=self-exit
    long mem_every = 1;               // emit M (memory) rows every N polls (engine S rows every poll)
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--interval-ms") && i + 1 < argc) interval_ms = atol(argv[++i]);
        else if (!strcmp(argv[i], "--seconds") && i + 1 < argc) { seconds = atof(argv[++i]); stop_at_wall = true; }
        else if (!strcmp(argv[i], "--max-lifetime") && i + 1 < argc) max_lifetime = atof(argv[++i]);
        else if (!strcmp(argv[i], "--state-file") && i + 1 < argc) state_file = argv[++i];
        else if (!strcmp(argv[i], "--mem-every") && i + 1 < argc) mem_every = atol(argv[++i]);
        else { fprintf(stderr, "usage: %s [--interval-ms N] [--seconds S] [--max-lifetime S] [--state-file F] [--mem-every N]\n", argv[0]); return 1; }
    }

    if (zesInit(0) != ZE_RESULT_SUCCESS)
        die("zesInit failed — export ZES_ENABLE_SYSMAN=1", ZE_RESULT_ERROR_UNINITIALIZED);

    uint32_t nd = 0;
    if (zesDriverGet(&nd, nullptr) != ZE_RESULT_SUCCESS || nd == 0) die("zesDriverGet", ZE_RESULT_ERROR_UNSUPPORTED_FEATURE);
    std::vector<zes_driver_handle_t> drivers(nd);
    zesDriverGet(&nd, drivers.data());

    std::vector<Dev> devs;
    for (uint32_t d = 0; d < nd; d++) {
        uint32_t ns = 0;
        if (zesDeviceGet(drivers[d], &ns, nullptr) != ZE_RESULT_SUCCESS) continue;
        std::vector<zes_device_handle_t> sd(ns);
        zesDeviceGet(drivers[d], &ns, sd.data());
        for (uint32_t i = 0; i < ns; i++) {
            Dev dv;
            dv.h = sd[i];
            char nm[256] = { 0 };
            zes_device_properties_t dp = { ZES_STRUCTURE_TYPE_DEVICE_PROPERTIES, nullptr };
            if (zesDeviceGetProperties(sd[i], &dp) == ZE_RESULT_SUCCESS) {
                strncpy(nm, dp.core.name, sizeof(nm) - 1);
                printf("H,device,%s,deviceId=0x%x,vendorId=0x%x\n", nm, dp.core.deviceId, dp.core.vendorId);
            }
            dv.name = nm;
            // engines
            uint32_t ne = 0;
            ze_result_t erc = zesDeviceEnumEngineGroups(sd[i], &ne, nullptr);
            printf("H,enum_engines,%s,rc=%d,count=%u\n", dv.name.c_str(), (int) erc, ne);
            fflush(stdout);
            if (erc == ZE_RESULT_SUCCESS && ne) {
                std::vector<zes_engine_handle_t> eh(ne);
                zesDeviceEnumEngineGroups(sd[i], &ne, eh.data());
                for (uint32_t e = 0; e < ne; e++) {
                    zes_engine_properties_t p = { ZES_STRUCTURE_TYPE_ENGINE_PROPERTIES, nullptr };
                    if (zesEngineGetProperties(eh[e], &p) != ZE_RESULT_SUCCESS) continue;
                    Eng en{ eh[e], p.type };
                    dv.engs.push_back(en);
                    printf("H,engine,%s,group=%d,handle=%u\n", dv.name.c_str(), (int) p.type, e);
                }
            }
            // memory (004-proven face)
            uint32_t nm2 = 0;
            if (zesDeviceEnumMemoryModules(sd[i], &nm2, nullptr) == ZE_RESULT_SUCCESS && nm2) {
                std::vector<zes_mem_handle_t> mh(nm2);
                zesDeviceEnumMemoryModules(sd[i], &nm2, mh.data());
                for (uint32_t m = 0; m < nm2; m++) {
                    zes_mem_properties_t mp = { ZES_STRUCTURE_TYPE_MEM_PROPERTIES, nullptr };
                    if (zesMemoryGetProperties(mh[m], &mp) != ZE_RESULT_SUCCESS) continue;
                    if (mp.location == ZES_MEM_LOC_DEVICE && !dv.mem) {
                        dv.mem  = mh[m];
                        dv.phys = mp.physicalSize;
                        printf("H,memory,%s,physical=%llu\n", dv.name.c_str(), (unsigned long long) mp.physicalSize);
                    }
                }
            }
            devs.push_back(dv);
        }
    }
    if (devs.empty()) die("no sysman devices", ZE_RESULT_ERROR_UNSUPPORTED_FEATURE);
    printf("H,poll_interval_ms,%ld\n", interval_ms);
    {   // clock bridge: mono_ns stamp + mono_ns/1e6 - offset = CLOCK_REALTIME ms
        struct timespec tm, tr;
        clock_gettime(CLOCK_MONOTONIC, &tm);
        clock_gettime(CLOCK_REALTIME, &tr);
        long long off = tr.tv_sec * 1000LL + tr.tv_nsec / 1000000LL
                      - (tm.tv_sec * 1000LL + tm.tv_nsec / 1000000LL);
        printf("H,epoch_offset_ms,%lld\n", off);
    }
    fflush(stdout);

    long long t_end = 0;
    if (stop_at_wall) t_end = mono_ns() + (long long)(seconds * 1e9);
    long long t_life = max_lifetime > 0 ? mono_ns() + (long long)(max_lifetime * 1e9) : 0;

    long long polls = 0, poll_min = -1, poll_max = 0, poll_prev = 0;
    long long cpu0 = thread_cpu_ns(), t0 = mono_ns();
    while (true) {
        long long t = mono_ns();
        if (stop_at_wall && t >= t_end) break;
        if (t_life && t >= t_life) break;
        if (state_file) {
            FILE * sf = fopen(state_file, "r");
            char st[16] = { 0 };
            if (sf) { if (fgets(st, sizeof st, sf)) {} fclose(sf); }
            // missing file => treat as ON (sampling allowed)
            if (!strncmp(st, "EXIT", 4)) break;
            if (sf && strncmp(st, "ON", 2)) {
                // OFF: idle (no device queries, no output), poll state file at 100 ms
                struct timespec req{ 0, 100000000L };
                nanosleep(&req, nullptr);
                continue;
            }
        }
        for (auto & dv : devs) {
            for (auto & en : dv.engs) {
                zes_engine_stats_t st = {};
                if (zesEngineGetActivity(en.h, &st) == ZE_RESULT_SUCCESS)
                    printf("S,%lld,%s,%d,%llu,%llu\n", t, dv.name.c_str(), (int) en.type,
                           (unsigned long long) st.activeTime, (unsigned long long) st.timestamp);
            }
            if (dv.mem && (polls % mem_every == 0)) {
                zes_mem_state_t ms = { ZES_STRUCTURE_TYPE_MEM_STATE, nullptr };
                if (zesMemoryGetState(dv.mem, &ms) == ZE_RESULT_SUCCESS)
                    printf("M,%lld,%s,%llu,%llu\n", t, dv.name.c_str(),
                           (unsigned long long) ms.free, (unsigned long long) ms.size);
            }
        }
        fflush(stdout);
        polls++;
        if (poll_prev) {
            long long dt = t - poll_prev;
            if (poll_min < 0 || dt < poll_min) poll_min = dt;
            if (dt > poll_max) poll_max = dt;
        }
        poll_prev = t;
        // sleep to next interval
        long long sleep_ns = interval_ms * 1000000LL - (mono_ns() - t);
        if (sleep_ns > 0) {
            struct timespec req{ sleep_ns / 1000000000LL, sleep_ns % 1000000000LL };
            nanosleep(&req, nullptr);
        }
    }
    long long cpu1 = thread_cpu_ns(), t1 = mono_ns();
    struct rusage ru{};
    getrusage(RUSAGE_SELF, &ru);
    printf("H,polls,%lld\n", polls);
    printf("H,poll_delta_ns_min,%lld\n", poll_min);
    printf("H,poll_delta_ns_max,%lld\n", poll_max);
    printf("H,cpu_frac_pct,%.4f\n", 100.0 * (double)(cpu1 - cpu0) / (double)(t1 - t0));
    printf("H,rusage_user_ms,%ld\n", (long)(ru.ru_utime.tv_sec * 1000 + ru.ru_utime.tv_usec / 1000));
    printf("H,rusage_sys_ms,%ld\n", (long)(ru.ru_stime.tv_sec * 1000 + ru.ru_stime.tv_usec / 1000));
    return 0;
}
