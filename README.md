# MiliCore-S1 双核 RISC-V 原型 v0.1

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

## 目前的硬件和固件

- 两个独立三级顺序核，同步取指、译码执行、阻塞访存与写回。写回前递、分支冲刷、同步异常和 mret。数据端口 req 保持到 ready，地址为字节地址，读数据为对齐的整字，写选通为小端。每核一个未完成数据请求。
- RV32I 基础指令和部分机器 CSR，含 mhartid、mtvec 直达模式、mepc、mcause、mtval、mscratch、部分 mstatus 和读零 mie。尚无异步中断、M/A/C、缓存、UART 或操作系统。未通过完整 RISC-V 一致性认证。
- 每核私有 RAM 0x00000000 起 32 KiB。共享 RAM 0x10000000 起 32 KiB。GPIO 置位和清零地址 0x20000000、0x20000004。邮箱状态兼置位和清零地址 0x20002000、0x20002004。外设按对齐 32 位访问。两核经轮询仲裁串行访问共享区和外设，邮箱采用轮询。
- 上电时 BRAM 载入同一份镜像，软复位不重新初始化 RAM。启动汇编只设置栈和 hart 参数，尚无通用 C 运行库和 BSS 清零。勿运行自修改代码。
- 核 0 发序号，核 1 回传异或结果。O_led[0] 和 [1] 每 32768、65536 轮分别翻转。[2] 为错误锁存，[3] 在完成 100 万轮后置位，以上均为逻辑电平。无应答会停在等待循环，当前无硬件超时检测。

## 本次验证

XSim 对照 4127 条 LUI 和整数运算写回值及 PC。双核汇编检查字节和半字读写、前递、跳转、CSR 和 8 次异常返回。C 演示在伪随机总线停顿下完成 1024 轮往返，共 72351 周期，6948 次两核同时申请时的仲裁。测试不覆盖所有指令组合、所有特权行为或上板百万轮目标。

布局布线后 2941 LUT、758 FF、24 RAMB36、0 DSP，3904 条可布线网络全部完成。已约束路径 WNS +4.567 ns、WHS +0.066 ns。复位输入和四路 LED 未指定外部 I/O 延迟。综合提示 RAM 按写使能拆分，实际占用与预算一致。

## 上板与验证

参考厂商跑马灯例程的引脚映射。V4 使用 SSTL135，KEY1 接 R14，LVCMOS33 上拉低有效。不同资料对 V4 所在 Bank 有 1.35 V 和 1.5 V 两种标注，其他板卡请先核对版本及供电。

通过 Vivado Hardware Manager 选择 `build/board.bit`，使用 Program Device 临时加载。也可在已连接本地硬件服务器的 Vivado Tcl Console 中执行 `source /path/to/scripts/load_volatile.tcl`，脚本要求仅有一条匹配的 Digilent 连接和一颗 xc7a35t。加载会替换当前运行设计，不写 Flash。

实测 DONE=1、CRC_ERROR=0。板上观察到以下状态，符合固件预期。KEY1 可重新启动测试。

| 面板标号 | 引脚 | 现象与含义 |
|---|---|---|
| LED4 | D22 | 核 0 每 32768 轮翻转 |
| LED3 | E22 | 核 1 每 65536 轮翻转 |
| LED2 | D21 | 熄灭，未锁存返回值校验错误 |
| LED1 | E21 | 完成 100 万轮往返后常亮 |
