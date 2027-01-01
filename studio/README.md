# MiliOS Studio

在 Windows x64 的 VS Code 中开发和调试 MiliCore-S1 的 MX01 应用。需要运行 MiliOS 2.8 系列桌面的开发板，推荐 2.8.1。下载只更新 RAM，不会烧写 Flash，也不会重新配置 FPGA。开发板断电恢复原启动配置时，请先按 V28.md 恢复桌面。

## 第一个窗口

1. 安装 Python 3.10 或更高版本（含 pip 和 Tk）与 Microsoft C/C++ 扩展。通过“扩展 → 从 VSIX 安装”选择本地包。仅打开可信项目。
2. 点击活动栏的芯片图标，选择“新建应用 → 窗口应用”，输入英文项目名并选父目录。插件自带 MX01 SDK、Zig 0.13.0 和 pyserial 3.5，首次解压可能需要一分钟。可在设置中指定 milios.python 或外部 milios.sdkRoot。
3. 打开“窗体设计器”，拖动文本和按钮，修改事件 ID，再点击“保存并生成 C 代码”。form.json 描述布局，src/form.generated.h 为生成文件。事件逻辑写在 src/main.c。模板用 1 增加数值、2 复位、3 退出。新按钮请自行添加事件分支。仅支持固定大小的单窗口、文本、个位数值和按钮，预览字体与板端字库略有差异。
4. 关闭其他占用串口的程序，选择“连接开发板”，选 CP210x 串口。按 Ctrl+Shift+B 编译，Ctrl+F5 编译、下载并启动。输出面板选择 MiliOS 查看日志。也可只下载 RAM。板上最多四个应用，每个含静态数据和 BSS 不超过 64 KiB。替换同名应用前请检查提示。
5. 通过 HDMI 或“远程桌面”操作。VNC 只用于 ETHA 隔离直连，电脑 192.168.1.100/24，板端 192.168.1.50，单客户端，无加密、无认证。已有窗口时使用原窗口。退出应用后可再次部署。

## F5 硬件调试

接入 JTAG 和串口，关闭已占用下载器的 Vivado Hardware Manager 目标。需要 Vivado 2021.1 和 RISC-V GDB。设置 milios.vivado 指向 vivado.bat。通过“选择 RISC-V GDB”选择 riscv32-esp-elf-gdb-no-python.exe。可用 MiliCore 工程的 scripts/get_gdb.ps1 获取并校验调试器。

打开项目根目录，在源代码行号旁设置断点。按 F5 后插件编译调试版本、下载到 RAM，启动 Vivado USER1 并在 hart 1 的 app_main 暂停。首连会等待 Vivado 启动。可用 F5 继续、F10 单步跳过、F11 单步进入、监视窗口和调用栈。两处硬件断点由四核共用，单步可能需要预留一个。编译优化可能合并代码行或移除局部变量。

断点暂停时四核一起停，VNC 和串口也会暂停。Shift+F5 断开并恢复执行，随后可单独停止应用。应用返回后系统仍会运行，请主动结束调试。如果窗口关闭异常，检查输出和 SDK 下 build/studio-vivado.log。仅在可信电脑上调试。

已有 MX01 项目可用侧栏的源码调试命令。要绑定 F5，在 .vscode/launch.json 添加如下配置。

~~~json
{"version":"0.2.0","configurations":[{"type":"milios","request":"launch","name":"MiliOS · 应用调试"}]}
~~~

应用使用 C 和 RV32 汇编，入口为 app_main。其余模板包含串口输出、计数器、LED 和调色板。组件授权见内置 wheel 中的原始许可。
