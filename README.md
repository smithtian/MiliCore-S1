# MiliCore-S1 v0.8 · 串口 Bootloader 与四核 FreeRTOS

米联客 MA703FA35T（xc7a35tfgg484-2），四核自研 RV32IMA，75 MHz。默认固件在每个核的私有 RAM 内运行一份独立的 FreeRTOS V11.1.0 内核，采用 AMP。各核独立调度，任务固定在创建它的核上。核间使用共享 RAM 与邮箱通信，不跨核传递 FreeRTOS 对象或私有指针。

[应用入口](firmware/rtos/app.c) · [内核配置](firmware/rtos/FreeRTOSConfig.h) · [CPU](rtl/rv32_core.sv) · [SoC](rtl/soc.sv) · [外设与引脚](peripherals-v0.6.md) · [裸机与 CoreMark](bare-metal-v0.6.md)

## 通过串口更新应用

首次使用须先通过 JTAG 加载一次包含 Bootloader 的 v0.8 [board.bit](build/board.bit)。如果 FPGA 正在运行本版，直接关闭串口终端，在项目根目录执行以下命令即可。应用运行在 BRAM，KEY1 和看门狗复位保留下载内容。掉电会丢失 FPGA 配置，重新加载 board.bit 后恢复其中的默认应用。本版不写 Flash。

~~~powershell
# 修改 firmware/rtos/app.c 后编译、下载、运行，并显示串口输出
python scripts/upload.py --port COM4 --monitor
~~~

按 Ctrl+C 退出监视并释放串口，板上应用继续运行。再次下载前关闭占用该端口的其他软件。以下命令可分别独立使用。

~~~powershell
# 编译并下载独立 Hello 示例
python scripts/upload.py --port COM4 --hello --monitor
# 直接发送已有的 FreeRTOS 包
python scripts/upload.py --port COM4 --image build/app.mci
# 应用失去响应时，等出现 Press KEY1 提示后按一下 KEY1
python scripts/upload.py --port COM4 --manual
~~~

[下载工具](scripts/upload.py) 使用 Python 3 和 pyserial 3.5。下载已有包只需 python -m pip install pyserial==3.5。新仓库首次在没有 Vivado 的电脑上编译还需 Git 和 python -m pip install --target build/tools ziglang==0.13.0 --no-deps。上游内核由编译脚本首次联网获取。指定实际 J3 端口。自动下载发送 ! 触发看门狗，当前应用状态会丢失。自定义应用应保留该命令或使用手动模式。

- [FreeRTOS 示例](firmware/rtos/app.c) 由 python scripts/rtos.py 编译，输出 build/app.elf、app.bin、app.mci。可在此基础上改写任务和外设逻辑。额外 C 文件须加入 scripts/rtos.py 的编译列表。
- [裸机示例](firmware/boot/hello.c) 由 python scripts/boot.py --hello 编译，生成 build/hello.mci。核 0 占用串口，其他核等待。发送 ? 可查看回复。
- 只向自己控制的板子下载可信的 .mci 文件。CRC32 检测传输损坏，不提供签名验证。MC08 OK 只代表四核镜像校验成功，应用是否正常运行请看后续输出。

[引导协议、内存布局与恢复步骤](bootloader-v0.8.md)

## 运行与观察

通过 Vivado Hardware Manager 对 xc7a35t 临时加载 build/board.bit。也可在已连接本地硬件服务器的 Vivado Tcl Console 中执行 source /path/to/scripts/load_volatile.tcl。配置会替换当前设计，不写 Flash。串口使用 J3 CP210x、115200 8N1、无流控。按 KEY1 重新启动。

引导器等待约 750 ms，再验证并启动应用。收到以下最后一行表示四个核都通过抢占检查，并完成两轮有序任务。看门狗复位时 WDT=1，KEY1 或重新配置后清零。

~~~text
MC08 READY
MC08 OK
MiliCore-S1 v0.8 FreeRTOS V11.1.0 WDT=0
PASS FreeRTOS AMP=4 preempt=4 queue=OK
~~~

每 100 个任务打印一次状态。jobs 是已完成的任务批次，ticks 依次是核 0 当前节拍和三个工作核处理该批次时的节拍。各核启动时间不同，计数允许有偏移。stack 是核 0 消费者任务历史最小剩余栈空间，单位为 32 位字。发送单字符 ? 可查询。小写 w 会主动触发看门狗复位，丢失运行状态。

| 指示灯 | v0.8 含义 |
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

第一条依次执行外设、裸机、Bootloader、FreeRTOS 四组 XSim 测试。第二条完成同样的回归后再综合、布局布线并生成 build/board.bit。两条命令均不会自动下载硬件。每次实现后复核 build/timing.rpt 和本次 Vivado 退出状态，避免使用上次留下的比特流。

若要更新 FPGA 配置内置的默认程序，依次运行 python scripts/rtos.py、python scripts/boot.py 和 ./scripts/rtos_sim.ps1，重新实现后下载。普通应用开发只用 upload.py。生成图形工程可在 build 目录执行以下命令，随后打开 vivado/MiliCore.xpr。已有工程请确保综合使用更新后的 demo.hex。

~~~powershell
& C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -source ../scripts/create_project.tcl
~~~

历史 v0.6 裸机自测请使用 ./scripts/run.ps1 -BareMetal -Implement。该配置没有 Bootloader，会替换 build/board.bit，恢复串口下载须重新加载 v0.8 配置。benchmark.ps1、serial_test.ps1 和 watchdog_test.ps1 仅适用于 v0.6。

## 调度、通信与开发边界

- 使用上游 GCC/RISC-V 移植层和 RISCV_MTIME_CLINT_no_extensions。mtvec 直达 freertos_risc_v_trap_handler。机器定时器产生 1 kHz 节拍，mtime 在 0x20003000，每核比较寄存器在 0x20003008 + 8×mhartid。ecall 用于主动切换。应用不要调用裸机 irq_init 或改写节拍比较寄存器。
- 核 0 的 producer 每 10 个节拍通过 xTaskDelayUntil 周期唤醒，把序号送入深度为 4 的静态队列。更高优先级的 consumer 阻塞在 xQueueReceive 上，收到序号后分发到核 1～3，逐一检查计算结果和节拍进展。每轮只允许一批在途，超时 50 个节拍触发断言。
- 请求写入 0x10000000 后通过邮箱置位。工作核每个节拍轮询并清除自己的位，先写结果和节拍，再经 fence 发布完成序号。三组槽地址分别为 0x10000010、0x10000020、0x10000030 加 4×核号。邮箱使用轮询，未开启 MSIE。外部中断默认未路由，启用前需实现相应的 FreeRTOS 中断处理。
- 各核低优先级 probe 首次运行时忙等，只有高优先级任务被定时唤醒并抢占后才会设置通过标志。此后 probe 阻塞休眠。每核还运行独立的 Idle 任务。
- 应用采用静态分配，任务栈每个 384 字，ISR 栈 256 字，Idle 栈 192 字，开启二级栈溢出检测。未启用动态堆和软件定时器。增加任务时需扩充 tcbs 和 stacks、检查优先级与链接上限。
- 每核 32 KiB 私有 BRAM，另有 32 KiB 共享 BRAM。当前镜像 9948 字节，含静态栈的 BSS 结束于 0x5340，顶部保留 4 KiB 启动栈。启动代码从保留区恢复 .data 并清零 BSS，适用于 KEY1 和看门狗软复位。共享 RAM 不自动清零，核 0 每次重建完成标志。
- v0.8 沿用 v0.6 的 FPGA 硬件，固件由 BRAM 启动。暂未集成独立 Flash 启动、DDR3 或跨核任务迁移。

## v0.8 验证记录

- 独立目录运行 scripts/run.ps1，通过外设、7967 次寄存器写回、裸机 1024 轮通信、引导器拒绝错误输入及四核启动、FreeRTOS 抢占与队列检查。重建的 demo.hex 与上板版本一致。
- Vivado 2021.1 在 75 MHz 下已约束路径 WNS +0.360 ns、WHS +0.036 ns，15399 条可布线网络全部完成。异步复位、LED、串口与 FEP1 没有外部 I/O 延迟约束。
- 实板 JTAG 临时配置一次，DONE=1、CRC_ERROR=0。随后通过 COM4 下载 Hello，核对串口问答。分别发送超长、错误 CRC 和中断的包，设备拒绝三次传输后通过 G 再次运行 Hello。串口换回 FreeRTOS 后，四核节拍、队列通信、看门狗重启和再次查询均通过。
- 直接使用 upload.py 重复切换，当前电脑已有编译缓存。单次从命令开始到收到 MC08 OK 并退出，Hello 用时 346 ms，FreeRTOS 用时 1394 ms。下载后未再运行 Vivado。
