# MiliCore-S1 双核 RISC-V 原型 v0.4

在米联客 MA703FA35T 上运行的双核 SystemVerilog SoC。两个自研 RV32IMA 流水核以 75 MHz 运行同一份 C 固件，通过共享 RAM 和邮箱通信。已在 XC7A35T 上完成 JTAG 临时加载和 LED 验证。目标器件为 `xc7a35tfgg484-2`。

[架构规划](architecture-v0.1.md) · [CPU](rtl/rv32_core.sv) · [双核系统](rtl/soc.sv) · [C 固件](firmware/main.c) · [仿真测试](verification/tb.sv)

## 复现

在 MiliCore 根目录用 PowerShell 运行。需要 Git、Python 3 和 C:/Xilinx/Vivado/2021.1。首次使用时脚本会通过 pip 在 build/tools 内安装 Zig 0.13.0，使用其 Clang 和链接器编译裸机固件。首次编译也会把 [EEMBC CoreMark](https://github.com/eembc/coremark/tree/96a71e474305e2ba177bcc5427a46f5429582bc8) 克隆到 build/coremark 并固定版本。构建需联网一次。CoreMark 使用上游 Apache-2.0 许可，仓库只维护本平台的移植层。

```powershell
./scripts/run.ps1
./scripts/run.ps1 -Implement
```

第一条生成 C 演示、汇编测试、Python 参考向量并执行 XSim。第二条重复测试并运行 Vivado。均不下载硬件。构建产物在 build 下，含 demo.elf、demo.hex、regression.log、area.rpt、timing.rpt、board.dcp 和 board.bit。新构建后须复核时序报告。

如需 Vivado 图形工程，先运行上述任一命令生成固件，再从仓库根目录执行以下命令。生成的工程为 `vivado/MiliCore.xpr`，顶层为 `board`。

```powershell
Set-Location build
& C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/create_project.tcl
```

在 build 目录可运行以下只读探测。

```powershell
& C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/probe.tcl -log probe.log -nojournal
```

## v0.4 多核同步

- 板上 50 MHz 输入经 MMCM 倍频 18、分频 12，生成 75 MHz。复位在锁定后同步释放。仿真直接给 SoC 施加 75 MHz，UART 分频 651。取指和读响应增加寄存器，私有 RAM 写入在 BRAM 写入沿完成。
- 仅 0x10000000 至 0x10007FFF 的 32 KiB 共享 RAM 支持原子操作，要求 4 字节对齐。对私有 RAM 或外设执行原子操作会触发访问异常。SDK 提供 spin_lock、spin_unlock 和 lrsc_inc，不能将私有栈上的变量用作跨核锁。
- LR.W 为每核保留一个字。任一核成功写入该字的任一字节会使相关预约失效。SC.W 无论成功与否都清除本核预约。AMO 支持交换、加、异或、与、或、有符号及无符号最小值和最大值。读改写期间阻止另一核获得总线，返回原值。访存按序且阻塞，aq/rl 无需附加乱序屏障。
- 启动时各核执行 512 次自旋锁临界区加一、LR/SC 重试加一和 AMOADD 加一。三项都达到 1024 且锁释放后进入邮箱通信。自旋锁不保证公平，禁止持锁时在同核中断中再次申请该锁。
- 核心计数器采用高低 32 位分段进位，读取时先提交前一条指令。汇编回归还覆盖全部 11 种字原子指令、非法编码、未对齐、区域异常、重复 SC 失败和另一核字节写入破坏预约。

## 固件与外设

每核实现 RV32I 基础指令、机器模式 CSR 子集和 8 条 M 扩展指令。乘法将操作数分成 17 位带符号的高低部分，用每核 4 个 DSP48E1 计算部分积并合并。除法逐位计算商，处理除零与有符号溢出。中断可取消未提交的长指令，mret 后从该指令重新执行。每核有 64 位 mcycle 和 minstret，可分高低 32 位访问，另有只读 cycle 和 instret 别名。

两个核在各自 32 KiB RAM 中执行同一镜像，启动时清空各自 BSS。共享 RAM 为 0x10000000 起的 32 KiB。每核先等待一次定时器中断，再通过机器软件中断交换序号和异或结果。每方向最多一条未确认消息。等待应答超过约一秒会锁存错误。异常入口使用直达 mtvec，支持 mie、mip 的 MSIP 和 MTIP 位，软件中断优先。测试 CoreMark 期间用共享字 0x10000008 暂停核 1 的应答超时检测。当前无外部中断控制器、C 扩展或 RTOS。

| 对齐的 32 位地址 | 用途 |
|---|---|
| 0x20000000 / 04 | LED 置位 / 清零 |
| 0x20001000 | 写发送、读接收并清除错误。发送忙时写入会触发访问异常 |
| 0x20001004 | bit 0 可发送，1 可读，2 接收溢出，3 帧错误 |
| 0x20002000 / 04 | 读邮箱状态、写一置位 / 写一清零，位 0 和 1 对应两个核 |
| 0x20003000 / 04 | 只读 mtime 低 / 高 32 位，每个 75 MHz 时钟递增 |
| 0x20003008 / 0C | 核 0 的 mtimecmp 低 / 高 32 位 |
| 0x20003010 / 14 | 核 1 的 mtimecmp 低 / 高 32 位 |

[固件接口](firmware/milicore.h) 提供 read_cycle、read_instret（低 32 位）、ticks、alarm_at、send、irq_init、getch_nowait 和精简 printf（%u、%x、%s、%c、%%）。仅核 0 使用 UART。UART 是单字节缓冲，查询请一次发一个问号。

### USB-UART

将 J3 接到电脑，CP2104 对应 FPGA TX R17、RX P16，115200 8N1，无流控。打开终端后按 KEY1 看启动输出，发送 ASCII 问号可查询当前轮数和定时中断次数。也可关闭串口终端，在仓库根目录运行以下命令。

```powershell
./scripts/serial_test.ps1
```

脚本自动选择唯一的 CP210x 串口，也可用 -Port 指定已确认的端口。收到两次递增轮数且 timer=1 才通过。IPC 报告的 ticks 是前 1024 轮的墙钟周期数，包含总线等待和其间的查询处理，除以 75 即微秒。它不是独立 CPU 跑分。

## 单核 CoreMark

串口发送小写 b 运行性能组，v 运行校验组。每组 1800 轮，测试时双核消息暂停，核 1 等待。两组分别用 0/0/0x66 与 0x3415/0x3415/0x66 种子。数据区共 2000 字节，静态分配于核 0 私有 BRAM。Clang 18.1.6，RV32IMA，-O2。关闭其他串口程序后，从仓库根目录执行：

```powershell
./scripts/benchmark.ps1
```

脚本依次运行两组，检查程序输出、耗时与双核通信恢复。每组需在 32 位计数差回绕前结束（75 MHz 下约 57.3 秒）。上游无浮点模式先将秒数取整，原始输出中的整数吞吐量有截断误差。下表用 1800 × 75000000 / cycles 换算。CPI 使用两个计数器相邻采样值估算。

| 组别 | cycles | instret | 秒 | 次/秒 | CPI | crcfinal |
|---|---:|---:|---:|---:|---:|---|
| 性能 | 1129524899 | 668666322 | 15.060332 | 119.519 | 1.689 | 0x65c5 |
| 校验 | 1129155357 | 666755964 | 15.055405 | 119.558 | 1.694 | 0x2822 |

两组均通过内置 CRC 校验。性能组比 v0.3 的 93.989 次/秒提升 27.2%，每 MHz 吞吐量从 1.880 降到 1.594。增设流水寄存器提高了可达频率，同时增加了跳转和访存开销。这是本机单核实测，未提交 EEMBC 认证。

## 本次验证

MA703FA35T 实板通过 CP210x 收到以下启动日志。前 1024 轮用时 2.11757 ms，平均约 155.10 个时钟周期。该数值来自本次固件的往返测试。随后连续两次问号查询收到 round=2021376 和 round=2022656，两次均为 timer=1。

```text
MiliCore-S1 v0.4 75MHz
LOCK=1024 LRSC=1024 AMO=1024 PASS
IPC 1024 PASS ticks=158818
IPC 1000000 PASS
```

XSim 核对 7967 次寄存器写回（含 2560 次 RV32M 运算），验证计数器跨低字进位和双核除法中断恢复，注入伪随机总线停顿。测试台以 115200 波特率向 RX 输入问号并独立解码 TX，校验启动行、查询响应和 1024 轮通过信息。此次运行每核各触发一次定时器中断，两个核各进入 1062 次软件中断。此测试未覆盖全部指令和特权行为。

布局布线后 4809 LUT、1797 FF、24 RAMB36、8 DSP48E1，6926 条可布线网络全部完成。已约束路径 WNS +0.446 ns、WHS +0.093 ns。异步复位、LED 和串口未指定外部 I/O 延迟。

在 build 目录运行以下脚本可对同一布线结果重算时序，不会改变硬件时钟。

```powershell
& C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/sweep.tcl
```

正常构建采用自动派生的 75 MHz 时钟，最终时序以 timing.rpt 为准。离线 sweep 脚本临时覆盖派生时钟，Vivado 会提示时钟覆盖。100 MHz 的估算建立裕量为 −2.888 ns，关键路径从核 0 的地址寄存器到退休计数器的使能端。实板未运行 100 MHz。

## 上板与验证

参考厂商跑马灯例程的引脚映射。V4 使用 SSTL135，KEY1 接 R14，LVCMOS33 上拉低有效。不同资料对 V4 所在 Bank 有 1.35 V 和 1.5 V 两种标注，其他板卡请先核对版本及供电。

通过 Vivado Hardware Manager 选择 `build/board.bit`，使用 Program Device 临时加载。也可在已连接本地硬件服务器的 Vivado Tcl Console 中执行 `source /path/to/scripts/load_volatile.tcl`，脚本要求仅有一条匹配的 Digilent 连接和一颗 xc7a35t。加载会替换当前运行设计，不写 Flash。

实测 DONE=1、CRC_ERROR=0。KEY1 可重新启动测试。等待百万轮完成后，在仓库根目录执行以下命令，用 XC7A35T FGG484 的 JTAG SAMPLE 读取 LED 输出，不驱动引脚。实板 100 次采样覆盖 LED1 到 LED4 的 1000、1001、1010、1011 四种组合。该检查不验证 USB 串口链路。

```powershell
& C:/Xilinx/Vitis/2021.1/bin/xsdb.bat scripts/sample_leds.tcl
```

| 面板标号 | 引脚 | 现象与含义 |
|---|---|---|
| LED4 | D22 | 核 0 每 4096 轮翻转 |
| LED3 | E22 | 核 1 每 8192 轮翻转 |
| LED2 | D21 | 熄灭，未锁存异常、超时或校验错误 |
| LED1 | E21 | 完成 100 万轮往返后常亮 |
