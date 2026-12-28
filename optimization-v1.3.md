# MiliCore-S1 v1.3 硬件资源优化

## 同一目标器件的布局布线结果

Vivado 2021.1，XC7A35T FGG484 -2，75 MHz。基线为提交 1fb5372，表中采用最终布线及物理优化后的结果。两版均保留 4 个 RV32IMA 核、每核 8 KiB 指令缓存、256 MiB DDR3L、原有外设与 MC08/MC12 引导协议。

| 指标 | v1.2 | v1.3 |
|---|---:|---:|
| LUT | 18,491（88.90%） | 16,092（77.37%） |
| 可用 LUT | 2,309 | 4,708 |
| FF | 10,882 | 9,468 |
| BRAM36 | 48 / 50 | 48 / 50 |
| DSP48E1 | 16 / 90 | 16 / 90 |
| 建立时间余量 WNS | +0.007 ns | +0.162 ns |
| 保持时间余量 WHS | +0.057 ns | +0.024 ns |

节省 2,399 个 LUT，较基线减少 12.97%。已约束路径均满足时序，24,903 条可布线网络全部完成布线。保持时间余量缩小，BRAM 仍占 96%。异步复位和部分外部 I/O 的时序约束范围沿用前版。

### LUT 变化来源

| Vivado 层级 | v1.2 | v1.3 | 差值 |
|---|---:|---:|---:|
| memory（MIG） | 6,048 | 4,750 | −1,298 |
| dut（四核与外设） | 12,386 | 11,280 | −1,106 |
| bridge（跨时钟域） | 56 | 62 | +6 |
| 顶层其余逻辑 | 1 | 1 | 0 |

[CPU](rtl/rv32_core.sv) 通过位反转复用左右移位器，共用有符号和无符号比较逻辑，合并 PC 相对地址计算和 JALR 地址加法。每核仍有独立乘除法器。Vivado 会跨模块合并或复制逻辑，表中的层级差值不能精确分摊到单个算子。

[DDR 桥](rtl/ddr_bridge.sv) 连接 [MIG 原生接口](scripts/ddr.prj)，省去 AXI 转换。CPU 字节地址向下对齐 16 字节，再转换成 x16 字地址。写掩码为低有效，数据和命令仅在两个 FIFO 同时就绪时提交，读命令发出后等待有效数据。原生接口没有 AXI 的写响应错误码，写应答代表 MIG 接受命令和数据。保留校准门控、读取末拍检查、总线超时及四阶段跨时钟握手。一次仅处理一个请求，指令缓存仍按八个字填充一行。

## 构建和验证

运行 ./scripts/run.ps1 -Implement 会重新生成 MIG 和比特流。旧版 AXI XCI 与当前 RTL 接口不兼容。若只运行 Vivado 工程，先在 build 目录依次执行 scripts/mig.tcl 和 scripts/build.tcl，使用新生成的 ddr_mig.xci。检查 build/area.rpt、hierarchy.rpt、route.rpt 和 timing.rpt。已安装 v1.2 引导器和应用的板子无需更新应用，串口的 v1.2 字样来自软件。

- XSim 通过 7,967 次写回、1,024 轮四核通信、指令缓存替换和故障、GPIO、PWM、UART、SPI、I²C、中断、看门狗、串口引导、Flash 回退、AMP 和 SMP 测试。
- [原生接口测试](verification/ddr_tb.sv) 检查校准前阻塞、命令和数据分别停顿、16 个字节掩码、四个读通道位置、地址上界和异常结束标志。
- 在生成 build/boot.bin 后运行 ./scripts/bench_sim.ps1。[联合测试](verification/bench_tb.sv) 从 BRAM 启动同一份四核测试程序，要求每核恰好填充 16,384 个指令字，累计 131,072 次 DDR 读、66,048 次 DDR 写。行为模型模拟握手与停顿，不模拟板级校准和物理带宽。
- 实板对比可在 v1.2 和 v1.3 两个 FPGA 配置下各运行 python scripts/ddr_bench.py --port COM4 --samples 3。该命令临时覆盖 BRAM 应用和部分 DDR，测试后看门狗重启，要求 Flash 中有可启动的 SMP 应用。每核分别冷、热调用 32 次同一段 2 KiB 代码，然后读写各自的 64 KiB 数据区。冷调用含 FENCE.I 开销。每阶段取四核最慢周期数，再取多轮中位数。
- python scripts/ddr_test.py --port COM4 会覆盖全部易失 DDR 内容并临时运行 AMP。随后用 python scripts/smp_test.py --port COM4 --ddr --restart 验证 Flash 加载和 DDR3 上的 SMP 调度。
