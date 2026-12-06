// 引擎层基准：量 librime 的每键成本，以及「我们每次按键取几次上下文」的差额。
//
// 用法：engine <数据目录> <轮数>
// 数据目录要指向一份**副本**（run.sh 用 clonefile 克隆 ~/Library/Rime）：直接用
// 真实目录会和正在运行的输入法抢 userdb 的 leveldb 锁，两边都读不到。
//
// 为什么要有这个基准：每键延迟的绝大部分是引擎的（万象方案的 Lua filter 是主要开销），
// 我们这层能做的是别在它之上再加无谓的上下文深拷贝。这里把两者分开量。
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <vector>

#include "rime_api.h"

static double now_us() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1e6 + ts.tv_nsec / 1e3;
}

/// 本进程 CPU 时间。机器一忙，wall time 会被别的进程拉高好几倍；
/// CPU 时间是同一份工作的可比口径。
static double cpu_us() {
    struct timespec ts;
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts);
    return ts.tv_sec * 1e6 + ts.tv_nsec / 1e3;
}

static void report(const char *name, const std::vector<double> &v) {
    if (v.empty()) return;
    std::vector<double> s = v;
    std::sort(s.begin(), s.end());
    auto at = [&](double q) { return s[std::min(s.size() - 1, (size_t)(q * s.size()))]; };
    double sum = 0;
    for (double x : s) sum += x;
    printf("%-34s n=%5zu p50=%8.1f p90=%8.1f p99=%8.1f mean=%8.1f µs\n",
           name, s.size(), at(0.5), at(0.9), at(0.99), sum / s.size());
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: engine <rime-data-dir> [rounds]\n");
        return 2;
    }
    const char *dir = argv[1];
    int rounds = argc > 2 ? atoi(argv[2]) : 40;

    RimeTraits traits = {0};
    traits.data_size = sizeof(RimeTraits);
    traits.shared_data_dir = dir;
    traits.user_data_dir = dir;
    traits.distribution_name = "fanginput";
    traits.distribution_code_name = "fanginput";
    traits.distribution_version = "0.1";
    traits.app_name = "rime.fanginput";
    traits.min_log_level = 3;

    RimeApi *api = rime_get_api();
    double setupStart = now_us();
    api->setup(&traits);
    api->initialize(&traits);
    if (api->start_maintenance(False)) api->join_maintenance_thread();
    RimeSessionId session = api->create_session();
    printf("setup: %.0f ms session=%llu\n", (now_us() - setupStart) / 1000.0,
           (unsigned long long)session);

    // 每轮打 5 个词，覆盖单字母、双字母、长词与常用词
    const char *words[] = {"nihao", "shijie", "women", "zhongguo", "fasong"};
    // wall 与 cpu 各记一份：wall 受机器负载影响，cpu 是同一份工作的可比口径
    std::vector<double> processKey, oneContext, threeContexts, processCpu, oneCpu, threeCpu;

    auto drain = [&](const char *word) {
        for (const char *p = word; *p; ++p) {
            api->process_key(session, (uint32_t)*p, 0);
            RimeContext ctx = {0};
            ctx.data_size = sizeof(RimeContext);
            api->get_context(session, &ctx);
            if (ctx.menu.num_candidates) api->free_context(&ctx);
        }
        api->clear_composition(session);
    };
    for (int r = 0; r < 3; r++) for (auto w : words) drain(w);   // 预热

    for (int r = 0; r < rounds; r++) {
        for (auto word : words) {
            for (const char *p = word; *p; ++p) {
                // ① 纯引擎（wall + cpu）
                double a = now_us(), ca = cpu_us();
                api->process_key(session, (uint32_t)*p, 0);
                double b = now_us(), cb = cpu_us();
                processKey.push_back(b - a);
                processCpu.push_back(cb - ca);

                // ② 改前的取数顺序：3 次 get_context（每次一份上下文深拷贝）+ get_commit
                double c0 = cpu_us();
                for (int i = 0; i < 3; i++) {
                    RimeContext ctx = {0};
                    ctx.data_size = sizeof(RimeContext);
                    api->get_context(session, &ctx);
                    if (ctx.menu.num_candidates) api->free_context(&ctx);
                }
                threeContexts.push_back(now_us() - b);
                threeCpu.push_back(cpu_us() - c0);

                // ③ 改后：一次 snapshot 取齐
                double f = now_us(), cf = cpu_us();
                RimeContext one = {0};
                one.data_size = sizeof(RimeContext);
                api->get_context(session, &one);
                if (one.menu.num_candidates) api->free_context(&one);
                oneContext.push_back(now_us() - f);
                oneCpu.push_back(cpu_us() - cf);
            }
            api->clear_composition(session);
        }
    }

    printf("\n引擎（%d 轮 × 5 词，逐键统计）:\n", rounds);
    report("process_key（引擎本体）", processKey);
    report("process_key CPU", processCpu);
    report("改前 每键上下文（3 次 get_context）", threeContexts);
    report("改前 每键上下文 CPU", threeCpu);
    report("改后 每键上下文（1 次 get_context）", oneContext);
    report("改后 每键上下文 CPU", oneCpu);

    api->destroy_session(session);
    api->finalize();
    return 0;
}
