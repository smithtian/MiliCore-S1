# v0.9 配置 Flash 与串口应用

## 正常更新

已安装启动配置的板卡上，日常只需要 J3 串口。默认命令会擦写一个应用扇区。下载时保持供电，等待 MC09 SAVED 和 MC08 OK。前者确认 Flash 数据与头部已回读校验，后者确认四核均完成装载。串口命令 ! 引发看门狗复位，因此紧接着运行的示例通常报告 WDT=1。上电或 KEY1 复位后 WDT=0。

~~~powershell
python scripts/upload.py --port COM4 --monitor
python scripts/upload.py --port COM4 --image build/app.mci
python scripts/upload.py --port COM4 --ram --hello --monitor
~~~

--ram 只运行一次临时程序。存在有效 Flash 应用时，下次复位恢复该应用。没有有效槽时，检查并使用当前 BRAM 内容，刚完成 FPGA 配置时其中包含出厂应用。如果应用不支持 ! 或卡死，可用 --manual，在提示后按 KEY1 进入 750 ms 引导窗口。只下载可信的程序，CRC32 不提供身份认证。

## 存储布局

本工程针对 MA703FA35T 核心板 U2，实测 JEDEC ID 为 20 BA 18，容量为 16 MiB。配置时使用 Master SPI x1，运行时通过 STARTUPE2 使用 CCLK。片选 T19，IO0～IO3 分别为 P22、R22、P21、R21。当前实现以 4.6875 MHz 操作，使用 0x6B 四线输出读取、8 个空时钟、0x02 单线页编程及 0xD8 扇区擦除。仅接受上述 JEDEC ID。未更改器件非易失配置寄存器。

| Flash 字节地址 | 分配 |
|---|---|
| 0x000000～0x1FFFFF | FPGA 启动配置保留区，含四核硬件、引导器和内置应用 |
| 0x200000～0xFDFFFF | 未分配，不供串口下载使用 |
| 0xFE0000～0xFEFFFF | 应用 A |
| 0xFF0000～0xFFFFFF | 应用 B |

应用槽以 64 KiB 为单位。头部前 20 字节是小端 32 位字，依次为 0x39434C4D、代数、载荷长度、载荷 CRC32 和前 16 字节的 CRC32。载荷从槽偏移 0x100 起，最多 24 KiB，应用入口仍为 0x1000。引导代码上限从 3 KiB 调整为 3584 字节，每核引导栈位于 0x0E00～0x0FEF。应用链接仍须为数据和栈留空间。

更新先在共享 RAM 校验整个下载包，再选择当前有效槽之外的扇区。擦除、分 256 字节页写入并读回校验载荷，最后写头部并回读。复位时从头部和内容均有效的槽中选最新一代。最新内容损坏会回退到旧槽。CRC 正确但程序逻辑有误不会触发自动回滚，可通过手动模式重刷。引导器限制写入范围，硬件没有对自定义机器模式程序提供写保护。

包格式沿用 [MC08](bootloader-v0.8.md)。收到 MC08 READY 后发送 P 表示持久化，U 表示仅装入 BRAM，G 表示直接校验并运行当前 BRAM。MC08 ERR FLASH 代表识别、擦写、等待或校验未通过。诊断时保留串口输出，避免连续盲重试。控制器寄存器为 0x20004610，读位 8 为忙，低 8 位为接收字节。写低 8 位为发送数据，位 8 保持片选，位 9 为四线接收，位 10 为高阻空时钟。

## 首次安装或更换 FPGA 硬件

只在更换板卡或更新 FPGA 配置时进行。此操作会中止当前设计并覆盖原有启动配置。先确认器件、接线、启动模式和两个应用扇区可用，备份整片 Flash 到独立位置。保留原始副本及其校验值。切勿在烧写过程中断电。

在仓库根目录运行 ./scripts/run.ps1 -Implement 并确认时序和比特流成功生成。接入唯一目标板，在 build 目录将下面的序列号和备份路径改为实物对应值。backup 会临时加载 Vivado 的 SPI 读取设计，写入一个此前不存在的备份文件。确认备份大小 16777216 字节且可读后，再单独执行 install。此命令仅对启动镜像涉及的扇区执行擦写和校验。reboot 仅触发从 Flash 重配，不写入数据。

~~~powershell
$vivado='C:/Xilinx/Vivado/2021.1/bin/vivado.bat'
$serial='板卡的 Digilent 数字序列号'
$backup='D:/backup/original.bin'
& $vivado -mode batch -source ../scripts/cfgmem.tcl -tclargs backup $serial $backup
Get-FileHash $backup
& $vivado -mode batch -source ../scripts/cfgmem.tcl -tclargs install $serial $backup
& $vivado -mode batch -source ../scripts/cfgmem.tcl -tclargs reboot $serial $backup
~~~

若需恢复安装前状态，应先备份最新数据，然后通过 Vivado Hardware Manager 为匹配器件选择原始整片 BIN，从地址 0 写入并校验。恢复整片会同时覆盖 A/B 槽。普通应用更新无需执行这些步骤。
