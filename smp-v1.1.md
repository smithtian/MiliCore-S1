# MiliCore-S1 v1.1 四核 FreeRTOS SMP

## 运行

需要 v1.0 的 DDR3 硬件与 MC08 引导器。FPGA 配置无需改动。安装依赖见 [README](README.md)。关闭占用 J3 的终端，在仓库根目录运行：

~~~powershell
python scripts/rtos.py --smp
python scripts/upload.py --port COM4 --image build/smp.mci --ram --monitor
~~~

按 Ctrl+C 退出监视后，可以用以下命令采样。测试期间不要向 UART 发送额外字符。

~~~powershell
python scripts/smp_test.py --port COM4 --samples 60
~~~

确认后用 python scripts/upload.py --port COM4 --bram 将当前 SMP 源码编译并保存到非活动槽。加 --ram 只在 RAM 运行。保存后可用 python scripts/smp_test.py --port COM4 --restart 验证看门狗重启和 Flash 自动加载。若要回退，使用 python scripts/upload.py --port COM4 --amp 重新保存 v1.0，应用失去响应时加 --manual 并按提示操作 KEY1。引导器选择 CRC 有效的最新槽，不会因应用运行异常自动切换槽。原有 scripts/ddr_test.py 会覆盖所有 DDR 内容并临时运行 AMP 示例，重启恢复已保存的应用。

## 如何判断只有一个内核

[入口](firmware/smp/context.S) 只让核 0 初始化共享 .data 和 .bss。[应用](firmware/smp/app.c) 仅启动一次 vTaskStartScheduler。核 1～3 等待引导器 RUN 之后的新邮箱信号，确认中断配置就绪，再从同一内核的 pxCurrentTCBs 数组恢复各自任务。四核分别取指，使用同一份就绪列表和延时列表。

- [端口](firmware/smp/port.c) 只在核 0 使能机器定时器中断。每 75,000 个时钟推进一次 Tick，所有核均接收软件中断。远端调度请求使用邮箱，当前核主动让出用 ecall。不要将邮箱复用为应用消息通道。
- [上下文切换](firmware/smp/context.S) 保存整数寄存器、mepc、mstatus 到任务栈，栈指针保存在任务控制块中。中断处理使用每核私有 4 KiB 栈。任务可跨核迁移，禁止让任务持有指向某核私有可变数据的指针。
- [链接布局](firmware/smp/link.ld) 保留 0x1000 起的 24 KiB 程序空间，每核代码和只读常量相同。0x10000000 起的共享 BRAM 用于内核状态、静态任务控制块、空闲任务和两把可重入锁。需要两把锁时先拿任务锁再拿 ISR 锁。AMO 只允许在共享 BRAM 使用。
- DDR3 里有 512 KiB heap_4 堆和 20 个静态工作栈。协调者与 4 个抢占测试任务通过动态分配创建。普通任务可用 xTaskCreate，限制运行核心用 xTaskCreateAffinitySet，位 0～3 分别对应四核。栈深度以 32 位字计。DDR 校准失败时不启动调度器。当前端口仅处理机器定时器、核间中断和任务让出，未接入外设中断。

## 自检与串口

协调者每隔 40 Tick 将自身亲和性切到下一个核，检查当前核、任务句柄和栈中标记。它逐一通知 20 个工作任务，前 4 个分别绑定一个核心，后 16 个允许任意核执行。工作任务用同一个互斥锁更新计数并向同一个队列回传编号、轮次和核号。协调者检查重复、遗漏、超时、亲和性及累计值。4 个低优先级探针在各自核上忙等，4 轮后结束忙等并阻塞。3 秒内未完成喂狗会复位。

~~~text
PASS SMP cores=4 workers=20 migration=15 queue=OK mutex=OK preempt=4
~~~

migration 和 mask 为十进制核掩码，15 表示协调者已经跑遍四核。每 25 轮打印一次报告。tick 是统一节拍，jobs 的四项相加应为 round 的 20 倍，ipi 是四核收到的软件中断次数，stack 是协调者历史最低剩余栈字数。串口 115200 8N1，发送单字符 ? 查询进度，d 查询 DDR 和空闲堆，w 或 ! 触发复位。

## 验证

运行 ./scripts/smp_sim.ps1 编译 SMP 与引导器并在 XSim 中验证。仿真用独立的 build/smp.hex，保留 build/demo.hex 作为 AMP 后备镜像。测试台监测四核的中断来源、ecall、DDR 访问及固件自检。完整 ./scripts/run.ps1 包含 AMP 和 SMP 两套回归。

实测记录（MA703FA35T，75 MHz）

- v1.1 应用 18,960 字节，CRC32 为 fb43d71f。XSim 自检时四核机器定时器中断分别为 132、0、0、0，软件中断分别为 14、131、137、132。
- RAM 试运行连续 60 次周期报告均通过，后续抽查累计 109,500 个工作项。写入备用槽后看门狗重启读到 MC09 B，四核通过启动自检，随后 6 次报告检查通过。第 150 轮各核分别完成 853、818、575、754 个工作项，堆剩余 517,056 字节。此次未做物理断电测试。
