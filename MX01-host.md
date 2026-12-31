# MiliCore-S1 · MX01 板主安装包

此包由板主保管。开发者仅需 MiliCore-App-SDK-MX01.zip。前提为兼容的 MiliCore-S1 四核 FPGA 配置、DDR3 和 MC12 二级引导器。无需改动 FPGA 即可在兼容 v2.0 硬件上试用。板子不在，当前版本已通过 RTL 仿真，尚未实板验收。

## 先在 RAM 试运行

使用 Windows x64、Python 和 pip。解压后在当前目录打开 PowerShell。选择 J3 实际 COM 端口，先关闭串口助手。以下操作会重启现有应用，保留 Flash。若当前应用不响应 !，加 --manual 并按提示按 KEY1。

~~~powershell
python -m pip install --no-index --find-links build/wheels --target build/tools pyserial==3.5
python scripts/upload.py --image shell.mci --port COM4 --ram --monitor
~~~

看到 MX01 READY 后按 Ctrl+C 释放串口。使用开发者包上传程序，验证 hi 和 pulse。Shell 是一个完整 FreeRTOS SMP 固件，取代当前运行的演示应用。再次运行不同的 .mxe 不需要重启 FreeRTOS。

## 可选的开机常驻

仅在实板试运行正常、确认允许写入应用 Flash A/B 槽后执行。此操作改变默认启动固件。不会保存小程序或修改 FPGA 启动区。切勿在传输中断电。

~~~powershell
python scripts/upload.py --image shell.mci --port COM4 --monitor
~~~

## 执行边界

Shell 在核 0 处理命令，核 1 的常驻任务从固定地址执行一个程序，核 2、3 仍由 SMP 调度。指令缓存由执行核在每次启动前刷新。DDR 0x40190000 为执行区，0x401A0000 至 0x401DFFFF 为四个程序槽，0x401E0000 为暂存区。每区 64 KiB。上传时先验证暂存区，运行前再次校验执行区。程序可直接访问机器态资源，API 没有安全隔离作用。不要把未审核的第三方程序下载到含重要数据或连接危险外设的板子上。
