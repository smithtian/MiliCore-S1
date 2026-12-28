# MiliCore-S1 v1.0 DDR3L 外部数据内存

> 本文描述 v1.0 至 v1.2 的 AXI 实现。v1.3 已转为 [MIG 原生接口](optimization-v1.3.md)，CPU 的地址映射保持不变。

## 接口与地址

MA703FA35T 的 35T 版本只有一颗 x16 DDR3L。参数取自随板 10_ddr_test 工程，对应 XC7A35T FGG484 -2、1.35 V、14 位行地址、10 位列地址和 8 个存储体。MIG 7 Series 4.2 使用 200 MHz 输入、400 MHz 内存时钟、800 MT/s、4:1 模式和 100 MHz、128 位 AXI4 用户接口。板上 50 MHz 时钟先经 BUFG，再由 MMCM 产生 75 MHz 和 200 MHz 两路时钟。

| 物理地址 | 用途 |
|---|---|
| 0x00000000～0x00007FFF | 每核私有 32 KiB BRAM，运行引导器、代码和任务栈 |
| 0x10000000～0x10007FFF | 32 KiB 共享 BRAM，存放跨核锁、邮箱数据、启动参数 |
| 0x20004620 | 只读 DDR_STATUS，位 0 表示校准完成且可用，位 1 表示总线请求超时 |
| 0x40000000～0x4FFFFFFF | 四核共享 256 MiB DDR3L，最后一个对齐字为 0x4FFFFFFC |

DDR3 用作可读写数据内存。CPU 从私有 BRAM 取指，串口包上限仍为 24 KiB，FreeRTOS 使用静态分配。DDR 不自动扩大程序空间、堆或栈。LR/SC、AMO 限于共享 BRAM，跨核互斥锁也应放在那里。

## C 应用

引入 [ddr.h](firmware/ddr.h) 后可使用 DDR_SHARED 定义静态缓冲区。链接脚本将其放入 NOLOAD 段，不占串口下载包空间。四个核的同名数组指向同一片物理内存。复位和掉电均不能作为清零手段，使用前由指定的核初始化，并用共享 BRAM 的同步变量通知其余核。

~~~c
#include "ddr.h"

static volatile u32 samples[1024 * 1024] DDR_SHARED;  // 4 MiB

int prepare_samples(void) {
    if (!(DDR_STATUS & 1u)) return -1;
    if (hart_id() == 0) {
        for (u32 i = 0; i < 1024 * 1024; ++i) samples[i] = 0;
        BARRIER();
    }
    return 0;
}
~~~

上例只负责填充，其他核必须等待核 0 的完成通知后再读取。另可用 ddr_word(offset) 按字节偏移访问，越界或非 4 字节对齐返回空指针。直接按偏移划区时须自行避开已分配变量，链接符号 __ddr_end 指向静态分配区后的首个地址。

[FreeRTOS 示例](firmware/rtos/app.c) 在 DDR 中保留 65536 行、每行 4 个字的 1 MiB 环形记录。核 0 写入任务序号，工作核检查序号并分别写结果，核 0 检查三个结果。行号按奇数步长置换，覆盖整个缓冲区。完成标志仍用共享 BRAM。启动时若 DDR 未就绪，示例报告 OFFLINE 并退回原有片内通信。串口发送 d 可随时查询是否真正使用 DDR。

## 总线与验证

[旧版桥接模块](https://github.com/smithtian/MiliCore-S1/blob/1fb5372/rtl/ddr_bridge.sv) 允许一个未完成事务。CPU 侧先锁存数据，跨时钟请求、应答使用双触发器及四阶段握手。写地址和写数据可分别握手，收到 B 响应才完成写操作。读操作等待读响应并按地址选择 32 位字。单次 AXI 传送对齐到 16 字节，通过 WSTRB 支持 8/16/32 位 CPU 写入。没有缓存、突发合并或多笔并发请求。访问 DDR 时共享总线会等待，四核使用轮询仲裁，吞吐量不等于芯片的标称带宽。

未校准时访问 DDR 会触发访问异常。AXI 返回错误或丢失 RLAST 也会触发异常。请求等待超过 2^20 个 CPU 周期（约 14 ms）会锁存超时并停止接受新的 DDR 请求，建议按 KEY1 重置控制器。看门狗复位只重启 SoC，未重新校准 MIG。

~~~
python scripts/ddr_test.py --port COM4
~~~

**全容量测试会覆盖 DDR3 中的所有数据并中止当前应用。** 仅在 v1.0 硬件上运行。测试工具通过串口临时加载独立程序，检查地址线、首尾地址、窄写，再让四个核各写 64 MiB，全部写完后交叉验证相邻核写入的区域。成功后临时恢复当前源码构建的 FreeRTOS，不改 Flash。全量遍历只覆盖一种地址相关数据模式，不能替代长期温度、电压或信号完整性测试。

XSim 使用 [v1.2 AXI 从机模型](https://github.com/smithtian/MiliCore-S1/blob/1fb5372/verification/axi_memory.sv) 检查跨核访问和通道停顿，使用 [旧版独立桥测试](https://github.com/smithtian/MiliCore-S1/blob/1fb5372/verification/ddr_tb.sv) 检查校准门控、拆分写握手、16 个字节选通、读通道和错误处理。模型不包含 DDR3 物理层，校准及容量须用实板检查。

## 硬件构建与时序

使用 Vivado 2021.1 打开工程前，在仓库根目录执行 ./scripts/run.ps1 -Implement，或在已有 demo.hex 的 build 目录分别运行以下两个批处理脚本。MIG 参数见 [ddr.prj](scripts/ddr.prj)，生成的 XCI、DCP 和厂商 IP 源文件留在 build 目录中。重新生成 IP 前请关闭使用它的 Vivado 工程。

~~~powershell
& C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/mig.tcl
& C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/build.tcl
~~~

[时序约束](scripts/ddr_cdc.tcl) 只作用于 bridge/held_reg 和 bridge/response_reg 这两组握手数据寄存器。发送侧同时锁存数据并拉高请求或应答，接收侧先经过两级同步，再在下一沿取数。即使两时钟边沿重合，取数也至少晚两个目标时钟周期。建立检查增加一个目标周期，保持检查维持原关系。控制信号和其他跨域路径没有整体豁免。修改握手深度或提前采样时必须重新核对这些约束。
