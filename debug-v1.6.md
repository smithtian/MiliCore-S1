# MiliCore-S1 v1.6 源码调试

CPU 仍使用自研 RV32IMA 和 USER1 调试通道。主机新增标准 GDB 远程协议服务，应用继续由 MC12 下载。当前没有标准 RISC-V DMI/DTM、OpenOCD、数据观察点或 FreeRTOS 任务感知。GDB 线程 1～4 分别代表 hart 0～3。任一核命中断点时，服务请求其余核暂停。各核可能停在不同周期。单步只执行选中核，继续则恢复全部核心。

## Windows 离线快速开始

从仓库根目录运行。使用 Python 3、Vivado 2021.1 和项目现有的 Zig 0.13.0。全新仓库可先执行 ./scripts/run.ps1 准备工具和固件。GDB 安装脚本使用 ESP-IDF v5.4.1 清单的 Windows x64 包和 SHA256，仅解压到 build/tools。

~~~powershell
./scripts/get_gdb.ps1
./scripts/gdb_sim.ps1 -BuildOnly
python verification/gdb_test.py
~~~

最后一条命令启动 XSim、调试服务和真实 RV32 GDB。测试台将 build/ddr_hello.bin 直接放入 DDR 模型，四核停在 0x40000000，应用启动代码让次核等待。此测试绕过串口和物理 TAP。测试切换核心、写寄存器、在 main 设置断点、执行 stepi、读写并还原 initialized 变量、执行 C 源码 step，最后 detach。调试服务日志在 build/link16.log，仿真日志在 build/xsim16.log。GDB 可能提示 CP1252 编码转换警告，本次英文符号和源码行解析正常。

VS Code 打开 MiliCore 目录，安装 Microsoft C/C++ 扩展。准备好 GDB 和 Zig 后选择 **MiliCore v1.6 - XSim / bare metal**，按 F5。预启动任务会构建固件和仿真、启动服务并等待连接。可在 firmware/boot/ddr_hello.c 的 if 语句处设置断点再继续。不要同时启动第二个服务。IDE 界面尚未实测，若连接失败可在两个终端分别执行以下命令排查。

~~~powershell
python verification/gdb_test.py --ide
~~~

~~~powershell
./build/tools/riscv32-esp-elf-gdb/bin/riscv32-esp-elf-gdb.exe -nx build/ddr_hello.elf
~~~

~~~gdb
set remotetimeout 30
target remote 127.0.0.1:3333
info threads
thread 1
hbreak main
continue
bt
delete breakpoints
stepi
print/x initialized
step
detach
~~~

## 连接开发板（待实测）

需先加载 v1.6 build/board.bit，板上应用与本地 ELF 必须对应。更换 FPGA 配置会重启当前设计。脚本不烧写 Flash，不替代串口下载。若使用默认 SMP 配置，先确保板上运行 build/ddr_app.mci。关闭 Vivado 中已打开的线缆目标，保持单条 Digilent 线缆与单颗 XC7A35T。先启动终端一，再启动终端二。

~~~powershell
python scripts/gdb_server.py
~~~

~~~powershell
C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source scripts/gdb_hw.tcl
~~~

看到 Listening on 127.0.0.1:3333 后在 VS Code 选择 Board / FreeRTOS SMP，或用上面的 GDB 命令改为 build/ddr_app.elf。连接即暂停四核并清除旧断点。已启动的系统可在 vTaskSwitchContext 下断点。常规 detach 清除断点并恢复四核。异常断开可能留下暂停状态或断点，重新连接后正常 detach。仅监听本机，3334 为传输连接，3333 为 GDB。每次连接只服务一个会话，请在可信开发机上使用。

## 边界和回归

- 四核共用一个断点地址，每个核各占一个比较器。普通断点和硬件断点都使用比较器。源码单步可能执行多条指令，-Oz 还可能合并行号或移除局部变量。当前支持常用寄存器、内存、断点和执行控制命令，未提供 GDB load 或复位功能。
- 仅允许四核全停时调试访存。私有地址 0～0x7fff 取自选中核，共享 RAM 为 0x10000000～0x10007fff，DDR3 为 0x40000000～0x4fffffff。禁止 MMIO。不要随意修改引导区、任务栈或末尾 64 KiB DDR 私有窗口。跨字写按字分次执行，失败可能已写入部分数据。
- USER1 帧格式沿用 [v1.5](debug-v1.5.md)。新增操作码 10 暂存数据，11 读对齐字，12 按字节掩码写对齐字，13 读取状态（0x4d431600 加忙位 0 和错误位 1），14 读取返回值。写入后各核下次恢复前刷新指令缓存。运行 ./scripts/debug_sim.ps1 验证扫描、访存和缓存，./scripts/smp_sim.ps1 -DdrBoot 验证实际 SMP 固件经串口加载、暂停、单步和恢复。
- XC7A35T 布线后 17,344 LUT（83.38%）、9,824 FF、32 BRAM36、16 DSP。75 MHz 建立和保持余量分别为 +0.069 ns 和 +0.059 ns，26,495 条网络已布线。生成配置时仍有两条 MIG 输入缓冲和一条 PLL 缓冲警告。物理线缆时序、板上 DDR 和 IDE 待验证。
