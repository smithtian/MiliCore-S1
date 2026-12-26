# MiliCore-S1 双核 RISC-V 原型 v0.2

在米联客 MA703FA35T 上运行的双核 SystemVerilog SoC。两个自研三级流水核以 50 MHz 运行同一份 C 固件，通过共享 RAM 和邮箱通信。已在 XC7A35T 上完成 JTAG 临时加载和 LED 验证。目标器件为 `xc7a35tfgg484-2`。

[架构规划](architecture-v0.1.md) · [CPU](rtl/rv32_core.sv) · [双核系统](rtl/soc.sv) · [C 固件](firmware/main.c) · [仿真测试](verification/tb.sv)

## 复现

在 MiliCore 根目录用 PowerShell 运行。需要 Python 3 和 C:/Xilinx/Vivado/2021.1。首次使用时脚本会通过 pip 在 build/tools 内安装 Zig 0.13.0，使用其 Clang 和链接器编译裸机固件。build 目录可再生成。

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

## v0.2 固件与外设

两个核在各自 32 KiB RAM 中执行同一镜像，启动时清空各自 BSS。共享 RAM 为 0x10000000 起的 32 KiB。每核先等待一次定时器中断，再通过机器软件中断交换序号和异或结果。每方向最多一条未确认消息。等待应答超过约一秒会锁存错误。异常入口使用直达 mtvec，支持 mie、mip 的 MSIP 和 MTIP 位，软件中断优先。当前无外部中断控制器、M/A/C 扩展或 RTOS。

| 对齐的 32 位地址 | 用途 |
|---|---|
| 0x20000000 / 04 | LED 置位 / 清零 |
| 0x20001000 | 写发送、读接收并清除错误。发送忙时写入会触发访问异常 |
| 0x20001004 | bit 0 可发送，1 可读，2 接收溢出，3 帧错误 |
| 0x20002000 / 04 | 读邮箱状态、写一置位 / 写一清零，位 0 和 1 对应两个核 |
| 0x20003000 / 04 | 只读 mtime 低 / 高 32 位，每个 50 MHz 时钟递增 |
| 0x20003008 / 0C | 核 0 的 mtimecmp 低 / 高 32 位 |
| 0x20003010 / 14 | 核 1 的 mtimecmp 低 / 高 32 位 |

[固件接口](firmware/milicore.h) 提供 ticks、alarm_at、send、irq_init、getch_nowait 和精简 printf（%u、%x、%s、%c、%%）。仅核 0 使用 UART。UART 是单字节缓冲，查询请一次发一个问号。

### USB-UART

将 J3 接到电脑，CP2104 对应 FPGA TX R17、RX P16，115200 8N1，无流控。打开终端后按 KEY1 看启动输出，发送 ASCII 问号可查询当前轮数和定时中断次数。也可关闭串口终端，在仓库根目录运行以下命令。

```powershell
./scripts/serial_test.ps1
```

脚本自动选择唯一的 CP210x 串口，也可用 -Port 指定已确认的端口。收到两次递增轮数且 timer=1 才通过。IPC 报告的 ticks 是前 1024 轮的墙钟周期数，包含总线等待和其间的查询处理，除以 50 即微秒。它不是独立 CPU 跑分。

## 本次验证

MA703FA35T 实板通过 CP210x 收到以下启动日志。前 1024 轮用时 2.97064 ms，平均约 145.05 个时钟周期。该数值来自本次固件的往返测试。随后连续两次问号查询收到 round=2860032 和 round=2865664，两次均为 timer=1。

```text
MiliCore-S1 v0.2 50MHz
IPC 1024 PASS ticks=148532
IPC 1000000 PASS
```

XSim 核对 4127 次寄存器写回和双核异常测试，注入伪随机总线停顿。测试台以 115200 波特率向 RX 输入问号并独立解码 TX，校验启动行、查询响应和 1024 轮通过信息。此次运行每核各触发一次定时器中断，两个核分别进入 1050、1051 次软件中断。此测试未覆盖全部指令和特权行为。

布局布线后 3357 LUT、1038 FF、24 RAMB36、0 DSP，4506 条可布线网络全部完成。已约束路径 WNS +3.801 ns、WHS +0.076 ns。异步复位、LED 和串口未指定外部 I/O 延迟。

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
