# MiliCore-S1 v1.4 紧凑内存、固件和调试

## 硬件与应用的边界

在默认紧凑配置下，board.bit 包含 CPU、缓存、DDR3 控制器、外设和初始化为一级与二级引导程序的 BRAM。旧 MC09 槽中的有效镜像优先于内置镜像。MC12 引导器接收带长度和 CRC32 的裸二进制，装入 DDR3 后让四核从 0x40000000 开始执行。该过程不依赖 FreeRTOS API。

| 应用 | 构建命令 | 对应文件 |
|---|---|---|
| 四核 FreeRTOS SMP | python scripts/rtos.py --ddr | build/ddr_app.elf 和 build/ddr_app.mci |
| 单核裸机 | python scripts/boot.py --ddr-hello | build/ddr_hello.elf 和 build/ddr_hello.mci |

[裸机示例](firmware/boot/ddr_hello.c) 使用 [启动代码](firmware/start.S) 和 [SDK](firmware/sdk.c)，其余三个核停在等待循环。程序校验 .data 初值和 .bss 清零结果，发送 Bare metal DDR ready。单字符 ? 查询计数。装有 MC12 引导器的板子可以用下方命令试跑。临时下载会丢失当前运行状态，重启恢复已保存的程序。

~~~powershell
python scripts/boot.py --ddr-hello
python scripts/upload.py --port COM4 --image build/ddr_hello.mci --ram --monitor
~~~

[FreeRTOS 构建脚本](scripts/rtos.py) 把应用、tasks.c、queue.c、list.c、heap_4.c 与 [四核移植层](firmware/smp/port.c) 一起链接成一个 ELF。四个核心共用内核。新系统可复用 MC12、[链接布局](firmware/smp/ddr.ld) 和外设接口。单核移植需提供机器态异常入口、任务上下文切换、系统时钟和临界区。若要 SMP，还要处理次核启动、核间中断、共享栈、内核锁及调度。原子指令仅在共享 BRAM 有效。其他 RTOS 尚未移植。

## 调试范围

两种 DDR 构建均使用 -g，ELF 保留 DWARF 行号及符号，串口只发送 .mci。请保存与固件对应的 ELF 以便解析异常 PC。默认 -Oz 优化可能内联函数或移除局部变量。示例 FreeRTOS 应用在加 -g 前后生成的 19,136 字节载荷和 MC12 头完全一致。调试符号没有占用板上程序空间。

目前支持串口日志和 XSim 离线仿真。FPGA 配置 JTAG 尚未提供 RISC-V CPU 在线调试。要让 IDE 通过 GDB 调试，可先实现单核暂停、恢复、单步、寄存器和内存读写，再接入 RISC-V Debug Module、调试传输和 GDB 服务。四核联调还需处理同步暂停、断点后的指令缓存刷新、看门狗和定时器冻结。仅有 ELF 无法实现在线调试。

## 地址布局与兼容性

| 每核逻辑地址 | 紧凑配置 | 用途 |
|---|---|---|
| 0x0000～0x0FFF | 私有 BRAM | 一级引导器、引导栈、校验元数据 |
| 0x1000～0x2FFF | 私有 BRAM | 8 KiB 内置程序区，默认装载 MC12 引导器 |
| 0x3000～0x6FFF | DDR3 高端，每核独立 16 KiB | 旧 MC08 镜像和私有数据的扩展区 |
| 0x7000～0x7FFF | 私有 BRAM | 4 KiB 启动及中断栈 |

共享 BRAM 仍为 32 KiB，地址 0x10000000～0x10007FFF。DDR3 总容量仍为 256 MiB，最低 1 MiB 留给 MC12 镜像，应用的 .ddr 数据从 0x40100000 开始，最后 64 KiB（0x4FFF0000～0x4FFFFFFF）保留给四个私有窗口。物理地址为 0x4FFF0000 + 0x4000 × 核号 + (逻辑地址 & 0x3FFF)。分区只做地址映射，直接写入高端物理地址仍能破坏私有数据。旧应用若直接使用该区域，迁移前需重排数据。完整内存测试仍会覆盖整个 DDR3。

MC08 串口包上限仍为 24 KiB。长于 8 KiB 的旧包需要 DDR3 校准成功，短包若将 .bss 或其他数据放在扩展区也需要 DDR3。私有窗口取指经过各核指令缓存，标签区分私有和直接 DDR 地址。运行时修改代码后需执行 FENCE.I。MC12 上限仍为 1,048,320 字节。完全依赖片内 RAM 的旧程序可用 -LegacyRam。

## 离线构建与验证

~~~powershell
./scripts/run.ps1 -Implement
# 可选，生成每核 32 KiB 的旧配置，构建产物同名
./scripts/run.ps1 -Implement -LegacyRam
~~~

Vivado 图形工程默认使用 COMPACT=1 和 build/compact.hex。旧配置对应 COMPACT=0 和 build/demo.hex，生成图形工程时为 scripts/create_project.tcl 追加 -tclargs -legacy。-BareMetal 选用旧配置。仅更换应用无需重新综合。

| 实现后指标 | v1.3 | v1.4 紧凑版 |
|---|---:|---:|
| BRAM36 | 48 / 50 | 32 / 50 |
| LUT | 16,092 | 16,107 |
| FF | 9,468 | 9,471 |
| DSP | 16 | 16 |
| 75 MHz 建立 / 保持余量 | +0.162 / +0.024 ns | +0.112 / +0.039 ns |

Vivado 2021.1 完成 25,290 条网络布线。已约束路径满足时序。已有 Flash I/O 缓冲和 MIG 时钟相关 DRC 警告仍需结合实板检查。未做实板下载或物理断电验证。

- ./scripts/compact_sim.ps1 从 UART 发送最大 MC08 镜像，验证缺少 DDR 时拒收、内置 MC12 入口、四核私有数据隔离、栈、跨页执行、缓存标签冲突和 0x6FFC 最后一个指令字。
- ./scripts/smp_sim.ps1 -BareDemo 走同一 MC12 串口路径运行单核裸机示例。
- ./scripts/smp_sim.ps1 -DdrBoot 下载实际的 FreeRTOS 镜像，验证四核迁移、抢占、队列、互斥锁和统一 Tick。测试台为加快仿真而缩短串口位周期，不更改板上波特率。
