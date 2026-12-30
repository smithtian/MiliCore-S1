# MiliCore-S1 MCU SDK 2.0

适用米联客 MA703FA35T。四核 RV32IMA，75 MHz，每核 8 KiB 指令缓存，256 MiB DDR3。支持单核裸机和统一调度四核的 FreeRTOS V11.1.0 SMP。调试逻辑和应用构建接口已更新，保持 MC12 镜像格式及原串口协议。默认回归应用保留 v1.2 启动字符串。开发板未连接，本版为离线验证版。

## 第一次使用

在 Windows x64 上安装 Python 3.10 以上版本和 pip。解压到较短的路径，例如 D:\MC。以下命令在解压目录下的 PowerShell 中执行。应用开发无需安装 Vivado。离线包内附 Zig 0.13.0、pyserial 3.5 安装包和所需 FreeRTOS 源码。直接使用 Git 源码时首次 setup 需要联网。

~~~powershell
python sdk/mc.py setup
python sdk/mc.py new ../Hello -t blink
python sdk/mc.py build ../Hello
python sdk/mc.py ports
~~~

改动 ../Hello/src/main.c 后重新构建。out/app.elf 含调试信息，app.bin 是裸载荷，app.mci 带长度和 CRC32。默认 -Oz，附加 --debug 使用 -O1。src 可包含多层目录的 .c、.cpp、.S 文件，头文件放 include。C++17 是独立运行模式，不提供标准库、异常、RTTI 和全局动态构造。入口使用 C 链接。每次创建使用新目录，已有项目不会被覆盖。

| 模板 | 运行方式 | 可观察结果 |
|---|---|---|
| blink | 裸机 C | LED0 翻转，串口 ? 查询次数 |
| cpp | 裸机 C++17 | LED1 翻转 |
| loopback | 裸机外设测试 | SPI 回环与 I²C 无应答检查，保持扩展口高阻 |
| smp | 四核 FreeRTOS | 四个绑定任务向队列发送核号，控制台打印 mask=15 |

~~~powershell
python sdk/mc.py new ../MyOS -t smp
python sdk/mc.py build ../MyOS --debug
~~~

## 实板下载

以下命令会重启正在运行的应用。请将 COM4 换成 ports 检出的 J3 实际串口，先关闭其他串口工具。使用已安装 MC12 二级引导器的硬件。新调试功能需要更新 FPGA 配置。首次可用 Vivado Hardware Manager 临时加载 build/board.bit，重启后仍恢复旧 Flash 配置。旧 MC09 有效槽优先于内置引导器。首次升级及槽位详见 [启动说明](ddr-boot-v1.2.md)。

~~~powershell
python sdk/mc.py ram ../Hello --port COM4
python sdk/mc.py monitor --port COM4
~~~

monitor 使用 115200 8N1，Ctrl+] 退出。ram 只临时运行。确认程序正常后，明确执行下方命令才会写入应用 Flash 槽并改变后续启动应用。保留 mc_poll() 对 ! 的处理可自动重启，否则下载时加 --manual 并按提示按 KEY1。

~~~powershell
python sdk/mc.py flash ../Hello --port COM4
~~~

## 外设、内存与系统

应用包含 sdk/mc.h。mc_led、mc_delay_ms、mc_poll、mc_reboot 提供板级控制。io_config、gpio_read/set/clear、pwm_config、timer_start/stop、uart_try_put/get、irq_route 和 IO_WDT_* 在 firmware/io.h。mc_spi 和 mc_i2c 支持缓冲区传输及重复起始，返回 0 成功，负数为参数或忙、无应答、超时。扩展口需先配置复用、方向和外部上拉，具体见 [外设与引脚表](peripherals-v0.6.md)。在多任务应用中，单条总线和控制台都应由一个所有者使用或以互斥锁保护。裸机 irq_init 不应替换 FreeRTOS 异常入口。

每核私有 16 KiB BRAM 加 16 KiB DDR 映射窗口。0x10000000 为 32 KiB 共享 BRAM，原子操作仅在此区域有效。程序从 0x40000000 执行，单个 MC12 载荷最多 1,048,320 字节。大数组放 DDR_SHARED 段，从 0x40100000 开始，不自动清零。最后 64 KiB DDR 保留给私有窗口。详见 [地址说明](memory-v1.4.md)。

## 调试和任务分析

- 安装 VS Code 的 Microsoft C/C++ 扩展。执行 ./scripts/get_gdb.ps1 安装调试器，需要联网。打开新建项目目录，Ctrl+Shift+B 编译，任务面板提供 ram、flash、monitor。移动 SDK 后更新项目 .vscode 中的绝对路径。
- 实板调试时先下载对应固件。终端一执行 python sdk/mc.py debug，终端二在套件根目录执行 C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source scripts/gdb_hw.tcl。看到 3333 监听后按 F5 连接。连接会暂停四核并清除旧断点，正常 detach 恢复。JTAG 不写应用 Flash。两处独立硬件断点地址在四核共享，调试服务也兼容 v1.6 单断点硬件。详见 [GDB 操作](debug-v1.6.md)。
- 离线 F5 在套件根目录选择 XSim / bare metal，使用内置 ddr_hello 示例。仿真和物理 JTAG 工具使用 Vivado 2021.1。实际 VS Code 界面、线缆与实板下载尚未验证。
- GDB 线程 1～4 表示四个核心。SMP 模板和默认四核应用接收串口 t 输出任务编号、名称、状态、优先级、亲和掩码、历史最小剩余栈字节数、栈跨度和堆余量。状态 0～4 分别为运行、就绪、阻塞、挂起和已删除。minFree 接近零表示应增加栈。掩码不表示此刻所在核心。默认应用在第四轮额外采样，SMP 模板按需采样。单个任务调用 mc_snapshot() 或 mc_task_report()，默认最多 40 个任务，遍历栈有实时开销。暂停后在 GDB 用 source sdk/tasks.gdb 和 mc-tasks 查看最近一次完整采样。
- 可选 OpenOCD 实验仅用于仿真。./scripts/get_openocd.ps1 后依次运行 ./scripts/gdb_sim.ps1 -BuildOnly 和 python verification/openocd_test.py。主机虚拟 TAP 通过 remote_bitbang 提供部分 DMI 0.13 功能，FPGA 仍使用 USER1。验证了四核识别、PC 和 DDR 读取。没有硬件原生 DTM、程序缓冲区或硬件停机组，探测可见相关错误和警告。读取 mstatus 时会临时借用私有地址 0x7000，执行 CSR 指令并恢复该字、t0 和 PC，计数器仍会推进。不用于生产和实板。日常调试使用直接 GDB 路径。

## 构建与验证记录

- ./scripts/sdk_sim.ps1 验证四种模板。./scripts/debug_sim.ps1 验证双断点、单步、访存和缓存。./scripts/smp_sim.ps1 -DdrBoot 验证真实 MC12 下载和调度。完整 RTL 构建使用源仓库 ./scripts/run.ps1 -Implement，需要 Git 和 Vivado。SDK 包中预编译应用位于 prebuilt，整套回归应用在 build/ddr_app.mci。
- 实现后 LUT 16,570 / 20,800，FF 9,883，BRAM36 34 / 50，DSP 16。75 MHz 建立 / 保持余量 +0.137 / +0.020 ns，26,200 条网络布线完成。Flash I/O、MIG 输入和时钟缓冲警告仍需实板检查。本版未写入板载 Flash。
- 源码打包前执行 python -m pip download --only-binary=:all: --no-deps -d build/wheels ziglang==0.13.0 pyserial==3.5，准备对应构建产物后执行 python sdk/release.py。压缩包根目录 SHA256SUMS.txt 可核验各文件。内核固定 dbf70559b27d39c1fdb68dfb9a32140b6a6777a0，许可随源码附带。
