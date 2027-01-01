# MiliCore-S1 V2 · 四核 RISC-V MCU 开发套件

**[MiliOS 2.7 桌面](V27.md)** 支持图标、开始菜单、任务栏、文件浏览和壁纸切换。复用 2.6 视频硬件。

**[2.6 集成验证版](V26.md)** 包括 2D 加速、LVGL 中文窗口、串口鼠标、Flash 应用及数据文件、图形 SDK 和计数器示例。先通过 JTAG 和 RAM 验证，写入 Flash 前须确认分区。

**[2.1 视频开发版](V2.md)** 包含 MiliCore-S1 视频硬件、MiliOS 串口控制桌面和 MiliSDK 图形应用接口。尚待实板验证。

**MX01 常驻应用加载器** 见 [板主安装](MX01-host.md) 和 [应用开发](MX01.md)。使用 python sdk/export_apps.py 分别导出板主包与开发者 SDK。./scripts/shell_sim.ps1 验证完整运行流程，python verification/apps_test.py 验证独立安装包。

**[SDK 快速入门与发布说明](SDK-2.0.md)** 提供独立 C/C++ 和 FreeRTOS SMP 工程、外设驱动、串口下载、双断点、任务和栈分析。已通过离线验证。历史版本说明见下文。

**v1.6 离线验证** RV32 GDB 已连接 XSim 四核 RTL，验证 C 源码断点、单步和变量读写。见 [GDB 和 VS Code 操作指南](debug-v1.6.md)。实板 JTAG 和 VS Code 界面待验证。

**v1.5 离线验证** 支持按核暂停、恢复、指令单步、每核一个硬件断点、读写寄存器和 PC。新增自定义 USER1 接口和 [Vivado Tcl 调试操作指南](debug-v1.5.md)。该版本使用 Vivado Tcl 控制。

**v1.4 离线验证** 默认配置将 BRAM 使用率从 96% 降至 64%，DDR3 末尾 64 KiB 留给各核私有窗口。裸机和 FreeRTOS SMP 已通过仿真，固件版本字符串仍为 v1.2。见 [内存布局、裸机、RTOS 与调试说明](memory-v1.4.md)。

米联客 MA703FA35T（xc7a35tfgg484-2），四核自研 RV32IMA，75 MHz。默认应用从 0x40000000 执行，四核各有 8 KiB 指令缓存，共用一个 FreeRTOS V11.1.0 SMP 内核、1 kHz 时钟和 512 KiB 堆。串口下载上限为 1,048,320 字节。

**v1.3 硬件优化** 将 LUT 从 18,491 个降至 16,092 个（77.37%），保留 75 MHz、四核和每核 8 KiB 指令缓存。见 [资源对比及测试方法](optimization-v1.3.md)。已有 v1.2 引导器和应用可以继续使用，固件版本字符串仍为 v1.2。

**首次使用 DDR3 取指需安装支持该功能的 FPGA 配置和二级引导器。** 请阅读 [DDR3 启动和升级指南](ddr-boot-v1.2.md)。安装完成后普通应用更新只需串口。旧版硬件无法从 DDR3 取指。

[SMP 调度机制](smp-v1.1.md) · [SMP 示例](firmware/smp/app.c) · [内核配置](firmware/smp/FreeRTOSConfig.h) · [CPU](rtl/rv32_core.sv) · [SoC](rtl/soc.sv) · [外设与引脚](peripherals-v0.6.md) · [裸机与 CoreMark](bare-metal-v0.6.md)

## DDR3 外部内存

四核可以读写 0x40000000～0x4FFFFFFF 的 256 MiB 共享数据内存。v1.0 AMP 示例用 1 MiB 记录每批任务的输入和三核计算结果。发送单字符 d，返回 DDR status=1 active=1 和当前批次说明已校准且应用正在访问 DDR。详细用法见 [DDR3 开发指南](ddr-v1.0.md)、[C 接口](firmware/ddr.h) 和 [MIG 原生接口桥](rtl/ddr_bridge.sv)。

v0.9 板卡升级请先更新 FPGA 启动配置，再下载新应用。旧版硬件没有 DDR 寄存器，无法直接运行新版应用。升级 FPGA 后若先看到旧应用，这是引导器优先加载已保存的 A/B 槽。串口命令和 MC08 / MC09 协议标志保持兼容。MC08 超过 8 KiB 或使用私有扩展区时需要 DDR3 就绪。MC12 预留最低 1 MiB DDR 给程序，应用的 .ddr 区改从 0x40100000 开始。

## 通过串口更新应用

已安装 v1.2 启动配置和二级引导器的板子，直接关闭串口终端，在仓库根目录运行下方命令。**默认写入 Flash 并立即运行**，下次上电自动加载最新的有效应用。只临时试跑请加 --ram。新板请先阅读 [首次安装与回退](flash-v0.9.md)，仅通过 JTAG 加载 board.bit 无法让 FPGA 在断电后恢复配置。

~~~powershell
# 修改 firmware/smp/app.c 后编译、下载、运行，并显示串口输出
python scripts/upload.py --port COM4 --monitor
~~~

按 Ctrl+C 退出监视并释放串口，板上应用继续运行。再次下载前关闭占用该端口的其他软件。以下命令可分别独立使用。

~~~powershell
# 临时运行 Hello，保留原有 Flash 应用
python scripts/upload.py --port COM4 --hello --ram --monitor
# 保存已有的 FreeRTOS 包并运行
python scripts/upload.py --port COM4 --image build/ddr_app.mci
# 应用失去响应时，等出现 Press KEY1 提示后按一下 KEY1
python scripts/upload.py --port COM4 --manual
~~~

[下载工具](scripts/upload.py) 使用 Python 3 和 pyserial 3.5。下载已有包只需 python -m pip install pyserial==3.5。新仓库首次在没有 Vivado 的电脑上编译还需 Git 和 python -m pip install --target build/tools ziglang==0.13.0 --no-deps。上游内核由编译脚本首次联网获取。指定实际 J3 端口。自动下载发送 ! 触发看门狗，当前应用状态会丢失。自定义应用应保留该命令或使用手动模式。

- [SMP 示例](firmware/smp/app.c) 由 python scripts/rtos.py --ddr 编译，输出 build/ddr_app.mci。使用 --bram 下载 v1.1 时请加 --ram，以免改写引导器所在的旧槽组。串口发送 ? 查询任务进度，d 查询 DDR 和剩余堆。启动自检通过后显示 PASS SMP。验证脚本为 python scripts/smp_test.py --port COM4。
- [v1.0 AMP 示例](firmware/rtos/app.c) 由 python scripts/rtos.py 编译，输出 build/app.elf、app.bin、app.mci。可在此基础上改写任务和外设逻辑。额外 C 文件须加入 scripts/rtos.py 的编译列表。
- [裸机示例](firmware/boot/hello.c) 由 python scripts/boot.py --hello 编译，生成 build/hello.mci。核 0 占用串口，其他核等待。发送 ? 可查看回复。
- 只向自己控制的板子下载可信的 .mci 文件。CRC32 检测传输损坏，不提供签名验证。持久化下载须收到 MC12 SAVED（旧协议为 MC09 SAVED）。MC12 OK 或 MC08 OK 代表引导器校验成功，应用是否正常运行请看后续输出。

[Flash 分区与引导协议](flash-v0.9.md) · [v0.8 原始包格式](bootloader-v0.8.md)

## v1.0 AMP 兼容模式的运行与观察

使用 python scripts/upload.py --port COM4 --amp --ram 临时运行下述旧版。v1.4 默认内置 MC12 引导器，旧配置保留 AMP，Flash 中有效的应用优先。

上电后，FPGA 从配置 Flash 加载 SoC，然后 Bootloader 把旧版 AMP 应用复制到四份私有地址空间。串口使用 J3 CP210x、115200 8N1、无流控。按 KEY1 重新启动。

引导器等待约 750 ms，再验证并启动应用。以下示例从 A 区启动。MC09 B 表示从 B 区启动，没有分区行表示使用 BRAM 当前镜像。收到以下最后一行表示四个核都通过抢占检查，并完成两轮有序任务。看门狗复位时 WDT=1，KEY1 或重新配置后清零。

~~~text
MC08 READY
MC09 A
MC08 OK
MiliCore-S1 v1.0 FreeRTOS V11.1.0 WDT=0
DDR3 READY 256MiB history=1MiB
PASS FreeRTOS AMP=4 preempt=4 queue=OK
~~~

每 100 个任务打印一次状态。jobs 是已完成的任务批次，ticks 依次是核 0 当前节拍和三个工作核处理该批次时的节拍。各核启动时间不同，计数允许有偏移。stack 是核 0 消费者任务历史最小剩余栈空间，单位为 32 位字。发送单字符 ? 可查询。小写 w 会主动触发看门狗复位，丢失运行状态。

| 指示灯 | v1.0 含义 |
|---|---|
| LED1 | 四核抢占与队列自检完成后常亮 |
| LED2 | 断言、异常或栈溢出时点亮 |
| LED3 / LED4 | 每 50 / 25 批次翻转一次 |

关闭串口终端后，可用以下命令检查定期报告、即时查询和复位恢复。第二条会触发复位。

~~~powershell
./scripts/rtos_test.ps1 -Port COM4
./scripts/rtos_test.ps1 -Port COM4 -Watchdog
~~~

## 从源码构建

在仓库根目录用 PowerShell 执行。需要 Git、Python 3 和 C:/Xilinx/Vivado/2021.1。首次联网取得 Zig 0.13.0、裸机回归用的 CoreMark，以及 [FreeRTOS Kernel V11.1.0](https://github.com/FreeRTOS/FreeRTOS-Kernel/tree/dbf70559b27d39c1fdb68dfb9a32140b6a6777a0)（[MIT 许可](firmware/rtos/LICENSE-FreeRTOS.txt)）。构建脚本校验内核提交和已跟踪文件。第三方源码保存在 build 下。

~~~powershell
./scripts/run.ps1
./scripts/run.ps1 -Implement
~~~

第一条依次执行外设、裸机、Bootloader、QSPI、DDR 桥、FreeRTOS、紧凑内存及 DDR 启动等 XSim 测试。第二条完成同样的回归后再用 scripts/mig.tcl 生成并综合 MIG IP，完成 SoC 综合、布局布线并生成 build/board.bit。两条命令均不会自动下载硬件。每次实现后复核 build/timing.rpt 和本次 Vivado 退出状态，避免使用上次留下的比特流。

若要更新 FPGA 配置内置的默认程序，依次运行 python scripts/boot.py --stage2、python scripts/boot.py --compact 和 ./scripts/compact_sim.ps1，重新实现后下载。普通应用开发只用 upload.py。完成 -Implement 后可在 build 目录执行以下命令生成或更新图形工程，随后打开 vivado/MiliCore.xpr。已有工程请确认默认配置使用 COMPACT=1 和 compact.hex，-LegacyRam 对应 COMPACT=0 和 demo.hex。

~~~powershell
& C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/create_project.tcl
~~~

历史 v0.6 裸机自测请使用 ./scripts/run.ps1 -BareMetal -Implement。该配置没有 Bootloader，会替换 build/board.bit，恢复串口下载须重新加载 v1.0 配置。benchmark.ps1、serial_test.ps1 和 watchdog_test.ps1 仅适用于 v0.6。

## v1.0 AMP 调度、通信与开发边界

- 使用上游 GCC/RISC-V 移植层和 RISCV_MTIME_CLINT_no_extensions。mtvec 直达 freertos_risc_v_trap_handler。机器定时器产生 1 kHz 节拍，mtime 在 0x20003000，每核比较寄存器在 0x20003008 + 8×mhartid。ecall 用于主动切换。应用不要调用裸机 irq_init 或改写节拍比较寄存器。
- 核 0 的 producer 每 10 个节拍通过 xTaskDelayUntil 周期唤醒，把序号送入深度为 4 的静态队列。更高优先级的 consumer 阻塞在 xQueueReceive 上，收到序号后分发到核 1～3，逐一检查计算结果和节拍进展。每轮只允许一批在途，超时 50 个节拍触发断言。
- 请求写入 0x10000000 后通过邮箱置位。工作核每个节拍轮询并清除自己的位，先写结果和节拍，再经 fence 发布完成序号。DDR 在线时结果位于外部记录区，回退时位于 0x10000010 + 4×核号。节拍和完成序号分别位于 0x10000020、0x10000030 加 4×核号。邮箱使用轮询，未开启 MSIE。外部中断默认未路由，启用前需实现相应的 FreeRTOS 中断处理。
- 各核低优先级 probe 首次运行时忙等，只有高优先级任务被定时唤醒并抢占后才会设置通过标志。此后 probe 阻塞休眠。每核还运行独立的 Idle 任务。
- 应用采用静态分配，任务栈每个 384 字，ISR 栈 256 字，Idle 栈 192 字，开启二级栈溢出检测。未启用动态堆和软件定时器。增加任务时需扩充 tcbs 和 stacks、检查优先级与链接上限。
- 每核 32 KiB 私有 BRAM，另有 32 KiB 共享 BRAM。当前镜像 10556 字节，含静态栈的 BSS 结束于 0x55A0，顶部保留 4 KiB 启动栈。启动代码从保留区恢复 .data 并清零 BSS，适用于 KEY1 和看门狗软复位。共享 RAM 不自动清零，核 0 每次重建完成标志。
- v1.0 的配置 Flash 由四核共用。引导器独占访问，应用无须操作该控制器。当前不支持跨核任务迁移。

## v1.0 验证记录

- MA703FA35T（xc7a35tfgg484-2）使用 16900 LUT、10638 FF、40 BRAM、16 DSP。26883 条网络完成布线，已约束路径 WNS +0.047 ns、WHS +0.023 ns。DDR 引脚采用 MIG 约束，异步复位、LED、UART、FEP 及 Flash 未设置外部 I/O 延迟。
- XSim 检查外设、7967 次寄存器写回、裸机 1024 轮、串口错误包、QSPI 双槽回退、DDR 校准门控、AXI 拆分通道和异常。四核 FreeRTOS 模型完成 2 批任务，包含 12 次 DDR 读和 8 次 DDR 写。
- 实板校准成功，首尾地址、地址线、字节和半字选通通过。四核首次完整写入 67108864 个字用时 13.42 秒，交叉逐字校验完成时合计 41.80 秒。上述为串口记录的整段测试用时，包含 CPU 循环和仲裁开销。
- 实板已固化 v1.0，重新加载 FPGA 后从 Flash A 槽启动，四核任务、串口和看门狗重启检查通过。
