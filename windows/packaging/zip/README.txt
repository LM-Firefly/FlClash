FlClash keeps its data in this folder, so the whole FlClash folder can be moved
to another place or another computer.

- The first start copies the data of a FlClash already used on this Windows
  account. The original stays where it is.
- To update, exit FlClash and unzip the new version over this one. Your data is
  not in the zip, so it stays.
- To keep the data in the Windows account instead, exit FlClash and delete the
  "portable" folder. An update brings the folder back, so delete it again then.
- On a drive without file permissions, such as an exFAT USB drive, everyone who
  can read the drive can read your subscriptions, passwords and certificate
  keys. TUN works there only when FlClash is run as administrator.
- Start at login, the system proxy and the Helper for TUN are still registered
  with Windows.


FlClash 的数据保存在这个文件夹里，整个 FlClash 文件夹可以移到别的位置或别的电脑。

- 首次启动会复制当前 Windows 账号里原有的 FlClash 数据，原数据保留不动。
- 更新：退出 FlClash，把新版本解压覆盖。压缩包里没有你的数据，所以数据会保留。
- 想改回把数据存在 Windows 账号里：退出 FlClash，删除 portable 文件夹。更新会再次
  带来这个文件夹，届时需要再删一次。
- 在没有文件权限的磁盘上（例如 exFAT 格式的 U 盘），能读取该磁盘的人都能看到你的
  订阅、密码和证书私钥。在这种磁盘上，只有以管理员身份运行时才能使用虚拟网卡。
- 开机启动、系统代理和虚拟网卡用的 Helper 仍会写入 Windows 系统。
