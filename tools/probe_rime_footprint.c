// 量 librime 加载万象全量数据后的物理内存占用（phys_footprint）。
// 目的：键盘扩展在 iOS 上的 jetsam 上限约 30-60MB，本程序给出同一份数据在
// 进程里到底占多少，用来决定词表要不要裁、裁到多少。
//
// 编译（host 版 dylib）：
//   clang -o build/probe tools/probe_rime_footprint.c \
//     -I build/librime-ios/host/build/include -L build/librime-ios/host/build/lib \
//     -lrime -Wl,-rpath,@executable_path/../librime-ios/host/build/lib
// 运行：build/probe build/probe-rime-data
#include <mach/mach.h>
#include <rime_api.h>
#include <stdio.h>
#include <string.h>

static size_t footprint_mb(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
    return info.phys_footprint / (1024 * 1024);
}

static void stage(const char *name) { printf("%-28s %4zu MB\n", name, footprint_mb()); fflush(stdout); }

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: probe <shared-dir> [user-dir] [no-maintenance]\n"); return 2; }
    // 第二个参数给了就当可写用户目录：模拟 iOS 上 shared=只读 bundle、user=沙盒 的布局
    const char *user_dir = (argc > 2 && strcmp(argv[2], "no-maintenance") != 0) ? argv[2] : argv[1];
    RimeApi *api = rime_get_api();

    stage("基线（空进程）");

    RimeTraits traits = {0};
    traits.data_size = sizeof(RimeTraits);
    traits.shared_data_dir = argv[1];
    traits.user_data_dir = user_dir;
    traits.distribution_name = "FangInput";
    traits.distribution_code_name = "fanginput";
    traits.distribution_version = "0.1";
    traits.app_name = "rime.fanginput.ios";
    traits.min_log_level = 2;

    api->setup(&traits);
    stage("setup 后");
    api->initialize(&traits);
    stage("initialize 后");

    int skip_maintenance = 0;
    for (int i = 2; i < argc; ++i) if (strcmp(argv[i], "no-maintenance") == 0) skip_maintenance = 1;
    if (!skip_maintenance && api->start_maintenance(False)) {
        api->join_maintenance_thread();
    }
    stage(skip_maintenance ? "跳过 maintenance" : "maintenance 后");

    RimeSessionId s = api->create_session();
    printf("session=%llu\n", (unsigned long long)s);
    stage("create_session 后");

    const char *keys = "bushu";
    for (const char *k = keys; *k; ++k) api->process_key(s, (uint16_t)*k, 0);
    stage("输入 bushu 后");

    RimeContext ctx = {0};
    ctx.data_size = sizeof(RimeContext);
    if (api->get_context(s, &ctx)) {
        printf("候选数=%d 首个=%s\n", ctx.menu.num_candidates,
               ctx.menu.num_candidates ? ctx.menu.candidates[0].text : "-");
        api->free_context(&ctx);
    }
    stage("取候选后");

    // 模拟用户继续敲十几个音节，看词表页是否持续增长
    for (int i = 0; i < 12; ++i) {
        for (const char *k = "nihao"; *k; ++k) api->process_key(s, (uint16_t)*k, 0);
        api->process_key(s, 0xFF08, 0);
    }
    stage("多轮输入后");

    api->destroy_session(s);
    api->finalize();
    printf("完成\n");
    return 0;
}
