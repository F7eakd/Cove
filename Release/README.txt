Cove 0.9 • Apple silicon • macOS 14+
This kit contains the compiled client, helper and supervisor. It needs matching
engine binaries and geographic data from a local Happ or Cove installation.
Install Xcode Command Line Tools and Python 3. In this folder run
bash Assemble.command
or supply the path, for example
bash Assemble.command /Applications/Cove.app
Versions must match SHA256SUMS. A failed check stops assembly. The result
is ad hoc signed, not notarized. Read the firewall warnings before using TUN.

Для сборки нужны инструменты командной строки Xcode, Python 3 и совместимая
версия Happ или Cove. В Терминале откройте папку с этим файлом и выполните
bash Assemble.command
Скрипт проверит контрольные суммы файлов и создаст Cove.app в этой папке.
