# MiliCore-S1 v1.2 DDR3 启动指南

## 已升级板卡

关闭串口终端，在项目根目录运行。普通修改只需编辑 [应用](firmware/smp/app.c)，编译脚本使用 Zig 0.13.0 和 FreeRTOS V11.1.0，下载需要 pyserial 3.5。

~~~powershell
# 只试跑，断电或看门狗重启后恢复上次保存的应用
python scripts/upload.py --port COM4 --ram --monitor
# 保存并运行，下次自动加载
python scripts/upload.py --port COM4 --monitor
# 也可以分开编译和下载
python scripts/rtos.py --ddr
python scripts/upload.py --port COM4 --image build/ddr_app.mci
~~~

115200 8N1。Ctrl+C 退出监视，应用保持运行。单字符 ? 查看进度，d 查看 DDR 状态和堆余量。! 和 w 会重启。失去响应时下载命令加 --manual，等提示按 KEY1。新固件从 DDR3 运行，正常输出包含 MC12 OK、v1.2 DDR、DDR EXEC pc= 和 PASS SMP。四个十六进制 PC 均应位于 DDR3。

## 首次从 v1.1 升级

1. 先备份整片 16 MiB Flash，确认下表的两个 MC12 区间未被占用。使用 [构建流程](README.md) 生成并检查新 board.bit，确认时序通过。先通过 JTAG 临时加载，保留原有 Flash。仅更新软件无法给旧 FPGA 增加 DDR3 取指能力。
2. 临时运行 python scripts/upload.py --port COM4 --bootstrap --ram --monitor。它将 MC08 二级引导器临时装入 BRAM，再把 MC12 程序送到 DDR。也可用 python scripts/ddr_boot_test.py --port COM4 做整包上限测试。两种测试都会重启并覆盖易失内存，无 Flash 写入。
3. 通过后按 [配置区操作说明](flash-v0.9.md) 固化 v1.2 FPGA 配置。先用 python scripts/upload.py --port COM4 --stage2 安装二级引导器，再用 python scripts/upload.py --port COM4 保存第一个 DDR 应用。只有一级启动仍然可用时才能通过串口修复二级引导器。没有有效大应用时会显示 MC12 NO IMAGE 并等待下载。
4. python scripts/smp_test.py --port COM4 --ddr --restart 验证持久化启动。此操作会触发看门狗复位。常规检查用 python scripts/smp_test.py --port COM4 --samples 10。

使用 --bram、--amp、--hello 或旧 MC08 镜像会选择一级引导器。试用请加 --ram。持久化写入旧槽组会让最新的旧应用优先启动，并可能覆盖此前保留的版本。要恢复 DDR 启动，重新安装 --stage2。普通 DDR 更新无需重复安装二级引导器。

## 地址与执行约定

| Flash 范围（含末地址） | 用途 |
|---|---|
| 0x000000～0x1FFFFF | FPGA 配置预留 |
| 0xC00000～0xCFFFFF | MC12 应用 A |
| 0xD00000～0xDFFFFF | MC12 应用 B |
| 0xFE0000～0xFEFFFF | 原 MC09 槽 A |
| 0xFF0000～0xFFFFFF | 原 MC09 槽 B |

MC09 与 MC12 各自拥有 A/B 两槽，分别选取 CRC 正确的最新版本。一级引导器把二级引导器装入四份私有 BRAM。核 0 负责接收、写入、读回校验和发布。其他核在邮箱等待。各核执行 FENCE.I 后从 0x40000000 开始取指。32 KiB 共享 BRAM 继续存放内核状态和锁。DDR 代码区保留首个 1 MiB，其余 255 MiB 用于数据，包括 512 KiB 动态堆和工作栈。详见 [链接脚本](firmware/smp/ddr.ld)。直接使用 ddr_word(0) 会覆盖代码，应使用 DDR_SHARED 或分配的缓冲区。

每核指令缓存为 8 KiB 直接映射，行宽 32 字节。缺失时通过阻塞式总线读取八个字，完整填充后重新执行。读错报告指令访问故障。修改指令后需要先完成写入，再让每个执行核分别执行 FENCE.I。没有数据缓存、硬件代码写保护或自动跨核指令缓存失效。分支较多的大程序可能受冷启动和缓存冲突影响。

## MC12 包和容错

包头为 12 字节，依次为 ASCII MC12、32 位小端字节长度、32 位小端 CRC32（与 Python zlib.crc32 一致）。有效载荷为 4 字节对齐的裸二进制，首地址即入口。1 MiB 槽留出 256 字节头页，最大 0xFFF00 即 1,048,320 字节。传输最大包仅串口数据就约需 91 秒。

收到 MC12 READY 后 1 秒内发送 U 临时运行或 P 保存。按 MC12 HEADER、MC12 DATA 提示分别发送头和载荷。校验 DDR 后才允许擦除备用槽。以 64 KiB 为单位擦除所需扇区，写入载荷并读回检查 CRC，最后提交头页（魔数 M L 1 2、序号、长度、载荷 CRC、头前 16 字节 CRC）。MC12 SAVED 表示保存完成，MC12 OK 后跳转。掉电导致新槽不完整时可回退至上一个有效槽。CRC 只检测损坏，不验证发布者身份，也不能检测应用逻辑崩溃。

## 可复现测试

~~~powershell
python scripts/rtos.py --ddr --probe
python scripts/upload.py --port COM4 --image build/ddr_probe.mci --ram --monitor
~~~

[指令测试](verification/sweep.S) 在每核启动调度前执行展开的 16,384 条算术指令并比对结果，返回当前 PC。普通 --ddr 构建不包含这段测试。持久化探针后，可用 python scripts/smp_test.py --port COM4 --ddr --restart --probe 额外要求四个 PC 都超过 64 KiB。最大包测试另将起始跳转重定向至镜像末尾两条指令再返回。它只在 RAM 中运行。

## MA703FA35T 实测

- 75 MHz，Vivado 2021.1，全部 28,559 条可布线网络完成布线。已约束路径 WNS +0.007 ns、WHS +0.057 ns。占用 18,491 LUT、10,882 FF、48 个 BRAM36、16 个 DSP。后续变更须重新检查时序。
- XSim 覆盖缓存冲突与刷新、错误注入、7,967 次写回、四核 1,024 轮、MC08 下载、MC09 双槽回退、DDR 桥、AMP 和 SMP 回归。实板 MC12 拒绝长度为 0、5 和 1,048,324 的头及错误 CRC，随后在同一次会话中接收最大包，执行到 0x400FFEFC 后返回并通过 SMP 自检。最大包仅做 RAM 测试。
- 3,328 字节二级引导器保存到 MC09 A，MC09 B 保留 v1.1。84,752 字节 DDR 测试应用保存到 MC12 A，CRC32 为 fa5b55c9。看门狗重启和 FPGA 从 Flash 重配均自动运行，四核分别报告 PC 0x40014908。另测 19,136 字节普通应用临时下载成功。未进行物理断电测试或 MC12 双槽断电故障注入。
