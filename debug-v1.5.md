# MiliCore-S1 v1.5 四核调试

本版在每个核增加暂停、恢复、指令单步、一个硬件执行断点，以及暂停时读写 PC 和 x1～x31 的能力。x0 保持为零。FPGA 使用 BSCANE2 USER1，通过 [Vivado Tcl 脚本](scripts/debug.tcl) 操作。串口下载、MC12 和现有 ELF 的链接地址保持不变。

当前为自定义调试通道，尚未接入标准 RISC-V DMI、OpenOCD、GDB 和 IDE。暂不支持调试器读写任意内存、数据观察点、源代码单步或查看局部变量。调试端口允许持有 JTAG 访问权的人修改程序执行状态，仅用于开发板。

## 板子不在时

在仓库根目录执行以下命令。符号解析只需 Python 标准库，使用与串口固件对应的未剥离 RV32 ELF。

~~~powershell
python scripts/rtos.py --ddr
python scripts/symbol.py build/ddr_app.elf vTaskSwitchContext
python scripts/symbol.py build/ddr_app.elf 0x40000640
./scripts/debug_sim.ps1
C:/Xilinx/Vivado/2021.1/bin/vivado.bat -mode batch -nolog -nojournal -source verification/debug_host.tcl
./scripts/smp_sim.ps1 -DdrBoot
~~~

[调试测试台](verification/debug_tb.sv) 在 BSCANE2 用户侧模拟异步扫描信号，覆盖无效帧、按核暂停、GPR 和 PC、断点、乘法、存取、跳转、异常、FENCE.I、DDR3 缓存填充、阻塞写及看门狗。主机测试用模拟线缆验证命令编码、错误处理和 ELF 查询。DDR SMP 测试在真实固件开始调度后暂停四核，核 0 单步并检查退休计数，然后恢复四核继续执行自检。

## 实板验证步骤（尚未执行）

需要已加载 v1.5 board.bit 的单颗 XC7A35T、空闲的 Digilent JTAG 和支持 1 MHz 的线缆。仅更新应用无法给旧硬件添加调试端口。临时加载 bitstream 会重启现有设计。脚本本身不下载配置、不写 Flash。关闭 Hardware Manager 中已打开的目标，从仓库根目录启动新的 Vivado Tcl 会话。

~~~tcl
source scripts/debug.tcl
mc::connect
mc::cmd status
mc::cmd halt 15
set pc [mc::cmd pc 1]
mc::cmd read 1 2
mc::cmd step 1
mc::cmd pc 1
mc::cmd resume 15
mc::disconnect
~~~

第二个参数是核掩码，1、2、4、8 分别对应核 0～3，15 代表四核。读寄存器和 PC 只接受单核。返回 halted 的每一位表示对应核已停下。reasons 从低到高每核两位，0 运行，1 手动暂停，2 断点，3 单步。暂停请求等待该核完成已发出的访问，四核不保证同周期停下。单独暂停持锁的核心可能使其他核心一直等待。

以下例子在已连接时使用。先核对正在运行的镜像。命中断点时当前指令尚未执行。原地直接恢复会再次触发断点，可单步跨过或先清除。断开连接不会自动恢复 CPU 或清除断点。

~~~tcl
mc::cmd halt 15
set bp [mc::symbol build/ddr_app.elf vTaskSwitchContext]
mc::cmd break 1 $bp
mc::cmd resume 15
# 等待核 0 的 halted 位变为 1，检查原因
mc::cmd status
mc::cmd halt 15
mc::symbol build/ddr_app.elf [mc::cmd pc 1]
mc::cmd clear 1
mc::cmd resume 15
~~~

手动编辑用 mc::cmd write 掩码 寄存器编号 数值，修改 PC 用 mc::cmd jump 掩码 地址。地址需要四字节对齐。修改寄存器或跳转可能破坏调用栈及调度状态。建议先用裸机程序验证。

## CPU 行为与调试协议

- 旧指令完成写回后在 EX 前停下。访存故障优先处理。单步暂时屏蔽异步中断，遇同步异常停在异常入口。EBREAK 保持机器态异常语义。单步经过一次缓存缺失时会等待整行填充。
- 任意核暂停时冻结看门狗倒计时。仅全部暂停时冻结 mtime，单步期间可增加。暂停核的周期计数保持，外设、DDR 和 UART 继续工作，不保证外部输入不丢失。
- [扫描接口](rtl/debug_scan.sv) 使用 75 MHz 系统时钟同步采样，TCK 限制为 1 MHz 及以下。USER1 的 IR 为 6 位 0x02。每次 DR 扫描 56 位，低位先行。Capture 读出当前状态，Update 提交命令，下一帧发零读取结果。命令长度错误或头部不匹配时忽略。
- 请求从高到低为 0xD5（8 位）、操作码（4 位）、核掩码（4 位）、寄存器编号（8 位，仅低 5 位生效）、数据（32 位）。操作码 0～9 依次为状态、暂停、恢复、单步、设置断点、清除断点、读寄存器、写寄存器、读 PC、写 PC。
- 响应从高到低为 0x150（12 位）、原因（8 位）、暂停掩码（4 位）、最近一次读取值（32 位）。命令通过 JTAG Update 到达，状态实时变化，暂停和单步都需轮询完成。

## 离线实现结果

| Vivado 2021.1 实现后 | v1.4 | v1.5 |
|---|---:|---:|
| LUT | 16,107 | 16,933（81.41%） |
| FF | 9,471 | 9,784 |
| BRAM36 | 32 | 32 |
| DSP | 16 | 16 |
| 75 MHz 建立 / 保持余量 | +0.112 / +0.039 ns | +0.109 / +0.058 ns |

26,203 条网络已布线，布线错误为零。生成 bitstream 时有两条 MIG 输入缓冲和一条 PLL 缓冲警告。尚未验证实物线缆、BSCANE2 时序、板上 DDR3 和带调试的长时间运行。固件版本字符串保持 v1.2。
