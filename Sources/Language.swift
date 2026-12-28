import Foundation

private let strings: [String: [String]] = {
  let data = """
    Automatic|Автоматически|自动
    Groups|Группы|分组
    Ping group|Пинг группы|测试本组
    Rank all servers by latency|Сортировать все серверы по задержке|按延迟排列所有服务器
    Press ⌘V to paste a subscription or server links.|Нажмите ⌘V, чтобы вставить подписку или ссылки на серверы.|按 ⌘V 粘贴订阅或服务器链接。
    Paste a subscription, server links, Base64 or JSON.|Вставьте подписку, ссылки на серверы, Base64 или JSON.|粘贴订阅、服务器链接、Base64 或 JSON。
    Copy a subscription, server link, Base64 or JSON first.|Сначала скопируйте подписку, ссылку на сервер, Base64 или JSON.|请先复制订阅、服务器链接、Base64 或 JSON。
    Wait for the current operation to finish before importing.|Дождитесь окончания текущей операции перед импортом.|请等待当前操作完成后再导入。
    Disconnect before replacing the active server.|Отключитесь перед заменой активного сервера.|请断开连接后再替换当前服务器。
    Save or discard routing changes before importing.|Перед импортом сохраните или отмените изменения маршрутов.|导入前请保存或放弃分流更改。
    Subscriptions|Подписки|订阅管理
    Session traffic|Трафик за сеанс|本次流量
    Traffic used|Использовано|已用流量
    Remaining|Осталось|剩余流量
    Days left|Дней осталось|剩余天数
    Expires|Действует до|到期日
    Updated|Обновлено|更新时间
    Unlimited|Без лимита|不限
    Expired|Истекла|已到期
    Allowance|Лимит|总流量
    Transfer rate|Скорость|传输速率
    Refresh usage|Обновить данные|刷新用量
    Quick switch|Быстрый выбор|快速切换
    This provider did not report usage or expiry.|Провайдер не сообщил расход трафика или срок действия.|服务商未提供用量或到期时间。
    Auto switch|Автосмена|自动切换
    Change connection mode?|Изменить режим подключения?|更改连接模式？
    This turns off the kill switch and allows direct traffic.|Защита от утечек отключится, прямой трафик будет разрешён.|这将关闭断网保护并允许直连。
    App rules pause until you return to TUN. Without domain rules, all proxy requests use the server.|Правила приложений приостановятся до возврата в TUN. Без правил доменов все запросы к прокси пойдут через сервер.|应用规则将暂停，直至切回 TUN。没有域名规则时，所有代理请求都通过服务器。
    App rules are paused. Switch to TUN to use them.|Правила приложений приостановлены. Включите TUN, чтобы их применить.|应用规则已暂停，切换到 TUN 即可启用。
    Just now|Сейчас|刚刚
    Proxy selected|Через прокси|代理所选
    No active subscription|Нет активной подписки|没有正在使用的订阅
    Active|Активна|正在使用
    Remove subscription|Удалить подписку|删除订阅
    Remove subscription?|Удалить подписку?|删除订阅？
    This removes the group and its servers from Cove.|Группа и её серверы будут удалены из Cove.|这将从 Cove 移除该分组及其服务器。
    The current connection will continue until you disconnect or switch servers.|Текущее соединение сохранится до отключения или смены сервера.|当前连接将保留至断开或切换服务器。
    This server is connected for this session only.|Сервер подключён до конца сеанса.|此服务器仅在本次连接期间可用。
    Check this server’s connection and retry.|Проверьте соединение с сервером и повторите попытку.|请检查服务器连接并重试。
    Test via Cloudflare with a LibreSpeed fallback. Each attempt uses about 10 MB down and 3 MB up.|Тест через Cloudflare или резервный LibreSpeed. На попытку расходуется около 10 МБ на загрузку и 3 МБ на отдачу.|通过 Cloudflare 测速，备用服务为 LibreSpeed。每次尝试约下载 10 MB，上传 3 MB。
    Retry ping|Повторить пинг|重新测试延迟
    Retry ping to enable server tools.|Повторите пинг, чтобы включить проверки сервера.|重新测试延迟以启用服务器工具。
    Hide unreachable|Скрыть недоступные|隐藏无响应服务器
    No matching servers|Нет подходящих серверов|没有匹配的服务器
    Show all servers|Показать все серверы|显示全部服务器
    On|Вкл.|开
    Off|Выкл.|关
    Paste|Вставить|粘贴
    Add Subscription|Добавить подписку|添加订阅
    Open Subscriptions|Открыть подписки|打开订阅管理
    No subscriptions|Нет подписок|暂无订阅
    Servers from your active group will appear here.|Здесь появятся серверы активной группы.|当前组的服务器将显示在这里。
    Paste anywhere in Cove|Вставляйте на любой вкладке Cove|在 Cove 的任意标签页粘贴
    Press ⌘V outside a text field. Cove automatically recognizes subscription URLs, server links, Base64 and JSON.|Нажмите ⌘V вне текстового поля. Cove автоматически распознаёт ссылки на подписки и серверы, Base64 и JSON.|在文本框外按 ⌘V。Cove 会自动识别订阅地址、服务器链接、Base64 和 JSON。
    Imported servers appear in Servers. Paste the same subscription URL again to refresh it.|Серверы появятся на вкладке «Серверы». Чтобы обновить подписку, вставьте её ссылку ещё раз.|导入后可在“服务器”中查看。再次粘贴同一订阅地址即可刷新订阅。
    Traffic usage and days left appear here when your provider shares them.|Здесь появятся расход трафика и оставшиеся дни, если провайдер передаёт эти данные.|如果服务商提供流量用量和剩余天数，这些信息将显示在这里。
    Dock icon|Значок в Dock|程序坞图标
    White|Белый|白色
    Dark|Тёмный|深色
    Home|Главная|主页
    Favorites|Избранное|收藏
    Add to Favorites|Добавить в избранное|添加到收藏
    Remove from Favorites|Убрать из избранного|取消收藏
    Expand|Развернуть|展开
    Collapse|Свернуть|折叠
    All servers are in Favorites.|Все серверы в избранном.|所有服务器均已收藏。
    Servers|Серверы|服务器
    Routing|Маршруты|分流
    Tunnel helper|Служба TUN|隧道辅助工具
    Update|Обновить|更新
    Install|Установить|安装
    TUN requests approval once per build. The helper starts on demand.|Для каждой сборки нужно один раз разрешить установку службы TUN. Она запускается по запросу.|每个版本首次使用 TUN 时需要授权。辅助工具按需启动。
    Cove couldn’t start its tunnel helper. Check Background Items in System Settings or reinstall the helper in Cove settings.|Не удалось запустить службу TUN. Проверьте фоновые службы в Системных настройках или переустановите службу в Cove.|无法启动隧道辅助工具。请检查系统设置中的后台项目，或在 Cove 设置中重新安装辅助工具。
    Automatic server switching|Автосмена сервера|自动切换服务器
    Enable Cove notifications in System Settings to receive alerts.|Разрешите уведомления Cove в Системных настройках.|请在系统设置中允许 Cove 发送通知。
    After two failed checks, Cove alerts you and selects the fastest responding backup. With the kill switch, it uses previous pings.|После двух неудачных проверок Cove уведомит вас и выберет доступный сервер с наименьшей задержкой. При блокировке сети используются прошлые замеры.|连续两次检查失败后，Cove 会通知你并切换到延迟最低的可用服务器。开启断网保护时使用历史延迟。
    Server not responding|Сервер не отвечает|服务器无响应
    Cove is checking your other servers.|Cove проверяет другие серверы.|Cove 正在检查其他服务器。
    Checking backups…|Проверяем другие серверы…|正在检查备用服务器…
    Automatic switching paused. Choose a server manually.|Автосмена приостановлена. Выберите сервер вручную.|自动切换已暂停。请手动选择服务器。
    Couldn’t switch servers.|Не удалось сменить сервер.|无法切换服务器。
    Switching server…|Смена сервера…|正在切换服务器…
    No responding backup. Retrying…|Другие серверы не отвечают. Повторим позже.|暂无可用的备用服务器，稍后重试。
    Switched to a responding server.|Подключились к другому серверу.|已切换到可用服务器。
    Connection restored.|Связь восстановлена.|连接已恢复。
    Settings|Настройки|设置
    Language|Язык|语言
    Open at login|Запускать при входе|登录时打开
    Open Cove|Открыть Cove|打开 Cove
    Quit Cove|Выйти из Cove|退出 Cove
    Disconnected|Нет подключения|未连接
    Starting|Подключение…|正在连接
    Running|Подключено|已连接
    Stopping|Отключение…|正在断开
    Connect|Подключить|连接
    Disconnect|Отключить|断开连接
    Exit IP|Выходной IP|出口 IP
    Downloaded|Получено|已下载
    Uploaded|Отправлено|已上传
    Import a subscription or paste a server link.|Добавьте подписку или ссылку на сервер.|导入订阅或粘贴服务器链接。
    Preparing your connection…|Подготовка подключения…|正在准备连接…
    Press the power button to connect.|Нажмите кнопку питания для подключения.|点按电源按钮以连接。
    Server|Сервер|服务器
    Mode|Режим|模式
    Local proxy|Локальный прокси|本地代理
    System proxy|Системный прокси|系统代理
    Copy proxy address|Скопировать адрес прокси|复制代理地址
    All traffic|Весь трафик|全部流量
    Apply|Применить|应用
    Done|Готово|完成
    View|Раздел|视图
    Save routing changes?|Сохранить изменения маршрутов?|要保存分流更改吗？
    Save|Сохранить|保存
    Discard|Не сохранять|放弃更改
    Cancel|Отмена|取消
    Firewall lock requested|Блокировка трафика|防火墙锁定
    Release…|Снять…|解除…
    Lock network traffic?|Заблокировать прямой доступ к сети?|要阻止直连流量吗？
    Lock and connect|Заблокировать и подключиться|锁定并连接
    This clears existing firewall connections on this Mac, including remote sessions. Direct traffic stays blocked after disconnect or quit until you release the lock or restart macOS. The tunnel server IP and port remain reachable.|Текущие соединения, включая удалённые сеансы, прервутся. После отключения или выхода из Cove прямой доступ останется заблокирован до снятия блокировки или перезапуска macOS. IP и порт сервера туннеля останутся доступны.|这将中断此 Mac 上的现有连接，包括远程会话。断开或退出后，直连流量仍会被阻止，直到你解除锁定或重新启动 macOS。隧道服务器的 IP 和端口仍可访问。
    Allow direct traffic again?|Снова разрешить прямой доступ?|允许恢复直连吗？
    Release lock|Снять блокировку|解除锁定
    This removes Cove’s firewall rules. Apps can use the regular internet connection.|Правила Cove будут удалены из брандмауэра. Приложения смогут выходить в интернет напрямую.|这将移除 Cove 的防火墙规则，允许应用直接访问互联网。
    No servers|Нет серверов|暂无服务器
    Import a subscription or paste an exported configuration.|Добавьте подписку или вставьте конфигурацию.|导入订阅或粘贴已导出的配置。
    Search servers|Поиск серверов|搜索服务器
    skipped|пропущено|已跳过
    Refresh|Обновить|刷新
    Remove group|Удалить группу|移除分组
    Remove this group?|Удалить группу?|移除此分组吗？
    Remove|Удалить|移除
    Updating…|Обновление…|正在更新…
    Disconnect to import or remove servers.|Для импорта или удаления отключитесь от сети Cove.|请先断开连接，再导入或移除服务器。
    Speed test|Тест скорости|测速
    Test via Cloudflare (10 MB down, 3 MB up).|Тест через Cloudflare (загрузка 10 МБ, отдача 3 МБ).|通过 Cloudflare 测速（下载 10 MB，上传 3 MB）。
    Preparing…|Подготовка…|正在准备…
    Downloading…|Загрузка…|正在下载…
    Uploading…|Отдача…|正在上传…
    Stop|Остановить|停止
    Download|Загрузка|下载
    Upload|Отдача|上传
    Mbps|Мбит/с|Mbps
    Test failed|Не удалось измерить|测速失败
    Ping All|Пинг всех|全部测试
    Test every server in this group|Проверить все серверы в группе|测试此组中的所有服务器
    Stop after current tests|Остановить после текущих проверок|完成当前测试后停止
    Firewall lock restricts tests to the active server.|При блокировке сети доступна проверка только активного сервера.|启用断网保护时只能测试当前连接的服务器。
    Ping0 API key (optional)|Ключ API Ping0 (необязательно)|Ping0 API 密钥（选填）
    Check the Ping0 API key.|Проверьте ключ API Ping0.|请检查 Ping0 API 密钥。
    Check IP uses Proxycheck for free. Enter a paid Ping0 key to use its score instead. The Ping0 link opens the server IP report in your browser.|Бесплатная проверка IP выполняется через Proxycheck. С платным ключом используется оценка Ping0. Ссылка Ping0 открывает отчёт в браузере.|默认通过 Proxycheck 免费检查 IP。输入付费 Ping0 密钥后将改用 Ping0 评分。点按 Ping0 链接可在浏览器中打开报告。
    Score unavailable. Check the IP or try again later.|Оценка недоступна. Проверьте IP или повторите позже.|暂无评分。请检查 IP 或稍后重试。
    Free IP risk score via Proxycheck|Бесплатная оценка риска через Proxycheck|通过 Proxycheck 免费查询 IP 风险评分
    Open the Ping0 report in your browser|Открыть отчёт Ping0 в браузере|在浏览器中打开 Ping0 报告
    Time an HTTPS request through this profile.|Измерить время ответа по HTTPS через этот сервер.|测量通过此节点发出 HTTPS 请求的响应时间。
    Check this server IP with Ping0.|Проверить IP сервера через Ping0.|使用 Ping0 检查此服务器 IP。
    Ping|Пинг|测试延迟
    ms|мс|毫秒
    No reply|Нет ответа|无响应
    Risk|Риск|风险
    Check IP|Проверить IP|检查 IP
    Retry check|Повторить|重新检查
    Low risk|Низкий риск|低风险
    Elevated|Повышенный|风险较高
    High risk|Высокий риск|高风险
    Source|Источник|来源
    Subscription|Подписка|订阅
    Paste configuration|Конфигурация|粘贴配置
    Group name (optional)|Название группы (необязательно)|分组名称（可选）
    HTTPS subscription or happ://add/ link|Ссылка HTTPS или happ://add/|HTTPS 订阅或 happ://add/ 链接
    Happ compatibility uses a random device ID per provider. It may count as a new device.|Для совместимости с Happ каждому провайдеру передаётся отдельный случайный ID. Это может занять место в списке устройств.|为兼容 Happ，每个服务商都会收到单独的随机设备标识符。这可能会占用一个新设备名额。
    Paste links, Base64 or JSON. Cove imports individual outbounds and uses its own routing rules.|Вставьте ссылки, Base64 или JSON. Cove импортирует отдельные серверы и использует свои правила маршрутизации.|粘贴链接、Base64 或 JSON。Cove 会导入各个出站节点并使用自己的分流规则。
    Choose file…|Выбрать файл…|选取文件…
    Choose a UTF-8 text or JSON file.|Выберите текстовый файл в UTF-8 или JSON.|请选择 UTF-8 文本或 JSON 文件。
    Import|Импортировать|导入
    App rules and the kill switch require TUN.|Для правил приложений и блокировки нужен TUN.|应用分流和断网保护需要 TUN。
    Kill switch|Защита от утечек|断网保护
    Routing policy|Правило|分流策略
    Bypass|В обход|绕过代理
    Proxy only|Только прокси|仅代理
    Apps|Приложения|应用
    Domains|Домены|域名
    Exceptions suspended|Исключения приостановлены|例外规则已暂停
    Your saved rules resume when the kill switch is off.|После отключения защиты сохранённые правила снова заработают.|关闭断网保护后，已保存的规则将恢复生效。
    Disconnect to edit|Подождите…|请稍候…
    selected|выбрано|已选
    Revert|Сбросить|还原
    Apply changes|Применить|应用更改
    Search apps|Поиск приложений|搜索应用
    Clear search|Очистить поиск|清除搜索
    Selected|Выбранные|已选
    Turning on an app selects TUN mode.|При выборе приложения включится режим TUN.|选择应用后会切换至 TUN 模式。
    Selected apps connect directly.|Выбранные приложения подключаются напрямую.|所选应用将直接连接。
    Only selected apps and domains use the proxy.|Прокси используют только выбранные приложения и домены.|仅所选应用和域名使用代理。
    No apps selected|Приложения не выбраны|尚未选择应用
    No matching apps|Ничего не найдено|没有匹配的应用
    Show all apps|Показать все|显示所有应用
    Bypass these destinations|Подключаться напрямую|以下地址直连
    Proxy these destinations|Подключаться через прокси|以下地址使用代理
    Enter a domain, IP or CIDR per line. example.com includes subdomains. Use =example.com for an exact match.|По одному домену, IP или CIDR в строке. example.com включает поддомены. Для точного совпадения укажите =example.com.|每行输入一个域名、IP 或 CIDR。example.com 包含子域名。如需精确匹配，请输入 =example.com。
    Exceptions are suspended. Uses Cloudflare DNS through the proxy and requires a numeric server IP. Release the firewall lock separately after disconnecting.|Исключения отключены. DNS Cloudflare работает через прокси. Нужен числовой IP сервера. После отключения снимите блокировку вручную.|例外规则已暂停。通过代理使用 Cloudflare DNS，服务器地址须为数字 IP。断开后请手动解除防火墙锁定。
    Full routing uses Cloudflare DNS over the proxy. Selective routing uses the system resolver.|Для всего трафика используется DNS Cloudflare через прокси, для выборочной маршрутизации — системный DNS.|全局代理通过代理使用 Cloudflare DNS，选择性分流使用系统 DNS。
    Local port|Локальный порт|本地端口
    Bypass LAN|В обход ЛВС|绕过局域网
    Bypass local networks|Локальная сеть напрямую|绕过局域网
    App rules require TUN. Turn off all app switches to change modes.|Для правил приложений нужен TUN. Чтобы сменить режим, снимите выбор со всех приложений.|应用分流需要 TUN。切换模式前，请关闭所有应用开关。
    Use HTTP or SOCKS5 at 127.0.0.1 in the apps you configure.|Укажите прокси HTTP или SOCKS5 на 127.0.0.1 в нужных приложениях.|在所需应用中将 HTTP 或 SOCKS5 代理设为 127.0.0.1。
    Route apps that follow the macOS proxy settings.|Прокси используют приложения, которые учитывают настройки macOS.|使用 macOS 代理设置的应用将通过代理连接。
    Disconnect and release the firewall lock first.|Сначала отключитесь и снимите блокировку сети.|请先断开连接并解除防火墙锁定。
    Select an app or enter a domain to proxy.|Выберите приложение или укажите домен для прокси.|请选择应用或输入要代理的域名。
    Choose a local port from 1024 to 65535.|Укажите порт от 1024 до 65535.|请选择 1024 至 65535 之间的端口。
    Invalid network prefix.|Неверный префикс сети.|网络前缀无效。
    Enter a host name, IP or CIDR without a URL path.|Введите домен, IP или CIDR без пути URL.|请输入主机名、IP 或 CIDR，不要包含网址路径。
    Subscription download failed. Check connectivity and provider access.|Не удалось загрузить подписку. Проверьте сеть и доступ к провайдеру.|订阅下载失败。请检查网络及服务商访问权限。
    The pasted configuration could not be decoded.|Не удалось прочитать конфигурацию.|无法解析粘贴的配置。
    A network engine exited. Check permissions, server settings and the selected mode.|Сетевой процесс остановился. Проверьте разрешения, настройки сервера и режим.|网络进程已退出。请检查权限、服务器设置和连接模式。
    Cove could not unlock its saved profiles. Check Keychain access and reopen Cove.|Cove не удалось открыть профили. Проверьте доступ к связке ключей и перезапустите Cove.|Cove 无法解锁已保存的配置。请检查钥匙串权限并重新打开 Cove。
    The provider sent an unsupported-app notice instead of servers. Check device registration or request an Xray JSON or Base64 export.|Провайдер не поддерживает клиент. Проверьте регистрацию устройства или запросите Xray JSON либо Base64.|服务商提示不支持此客户端。请检查设备注册状态或索取 Xray JSON 或 Base64 配置。
    Reopen Cove to unlock your profiles.|Откройте Cove заново, чтобы разблокировать профили.|请重新打开 Cove 以解锁配置。
    Unlock your login keychain to access Cove profiles.|Для доступа к профилям разблокируйте связку ключей «Вход».|请解锁登录钥匙串以访问 Cove 配置。
    Profile encryption failed.|Не удалось зашифровать профиль.|配置加密失败。
    Release the kill switch before starting a split route.|Перед раздельной маршрутизацией снимите блокировку сети.|请先解除断网保护再开始分流。
    An existing system proxy is enabled. Turn it off first or choose Local proxy.|Системный прокси уже включён. Отключите его или выберите локальный прокси.|系统代理已启用。请先将其关闭或选择本地代理。
    The virtual interface is in use. Disconnect the previous session first.|Сетевой интерфейс занят. Завершите предыдущее подключение.|虚拟接口正在使用中。请先断开上次连接。
    Port collision. Try connecting again.|Порт занят. Повторите подключение.|端口冲突。请重新连接。
    The local transport could not start.|Не удалось запустить локальный прокси.|无法启动本地代理。
    Startup timed out. Check authorization and the selected interface.|Время подключения истекло. Проверьте разрешения и сетевой интерфейс.|启动超时。请检查权限和所选网络接口。
    Unlock failed or was cancelled. Check the firewall before reconnecting.|Блокировка не снята. Перед повторным подключением проверьте брандмауэр.|解除锁定失败或已取消。请在重新连接前检查防火墙。
    Use an HTTPS subscription URL. For a server link, choose Paste configuration.|Введите HTTPS-ссылку на подписку. Для ссылки на сервер выберите «Конфигурация».|请使用 HTTPS 订阅链接。对于服务器链接，请选择“粘贴配置”。
    The provider reports a device limit. Check registered devices in your subscription account.|Достигнут лимит устройств. Проверьте список устройств в личном кабинете.|已达到设备数量上限。请检查订阅账户中的已注册设备。
    The provider rejected the subscription request. Check the URL or use an export.|Провайдер отклонил запрос. Проверьте ссылку или импортируйте файл.|服务商拒绝了订阅请求。请检查链接或导入配置文件。
    The subscription exceeds 8 MB.|Размер подписки превышает 8 МБ.|订阅超过 8 MB。
    The provider returned binary data. Export plain profiles.|Провайдер вернул двоичные данные. Запросите текстовую конфигурацию.|服务商返回了二进制数据。请导出纯文本配置。
    Use TUN for app rules, or remove the app list.|Для правил приложений включите TUN или очистите список приложений.|请选择 TUN 或移除应用规则。
    Limit this profile to 2,000 destinations and 300 apps.|Допускается до 2 000 адресов и 300 приложений.|每个配置最多可包含 2000 个目标地址和 300 个应用。
    The kill switch needs full TUN routing without exceptions.|Для защиты от утечек включите TUN без исключений.|断网保护需要无例外规则的全局 TUN 模式。
    Invalid server configuration.|Некорректная конфигурация сервера.|服务器配置无效。
    Invalid profile structure.|Некорректная структура профиля.|配置结构无效。
    This outbound uses local files, a chain or unsupported socket options.|Сервер использует локальные файлы, цепочку прокси или несовместимые настройки сокета.|该节点使用了本地文件、代理链或不支持的套接字选项。
    Enter a server link or a subscription of up to 8 MB.|Введите ссылку на сервер или подписку размером до 8 МБ.|请输入服务器链接或不超过 8 MB 的订阅。
    This is an encrypted Happ subscription. Ask the provider for a standard subscription URL or an Xray JSON export.|Подписка Happ зашифрована. Запросите обычную ссылку или конфигурацию Xray JSON.|这是加密的 Happ 订阅。请向服务商索取标准订阅链接或 Xray JSON 配置。
    No supported outbound in this JSON. Import a server or an outbound list.|В JSON нет совместимых серверов. Импортируйте сервер или список подключений.|此 JSON 中没有支持的出站节点。请导入服务器或出站列表。
    No usable server links. Try a Base64 subscription, share links or an outbound JSON export.|Не найдены ссылки на серверы. Попробуйте подписку Base64, ссылки или JSON.|未找到可用的服务器链接。请尝试 Base64 订阅、分享链接或出站 JSON 配置。
    Incomplete or unsupported server link.|Неполная или неподдерживаемая ссылка на сервер.|服务器链接不完整或不受支持。
    Legacy HTTP/2 links require a compatible provider export.|Для старых ссылок HTTP/2 нужен совместимый файл от провайдера.|旧版 HTTP/2 链接需要服务商提供兼容的配置文件。
    Unsupported link transport. Import the original Xray outbound JSON.|Этот транспорт не поддерживается. Импортируйте исходный JSON сервера Xray.|不支持此传输方式。请导入原始 Xray 出站 JSON。
    Kill switch requires one numeric server IP and a fixed port. Use the provider’s IP profile and keep its TLS server name.|Для защиты от утечек нужен один IP и фиксированный порт. Используйте профиль с IP, сохранив имя сервера TLS.|断网保护需要一个数字 IP 和固定端口。请使用服务商提供的 IP 配置并保留 TLS 服务器名称。
    Choose an encrypted, fixed-endpoint transport for the kill switch.|Для защиты от утечек выберите шифрованное подключение с постоянным адресом.|断网保护需要使用固定地址的加密连接。
    Use an encrypted profile with certificate verification enabled.|Выберите зашифрованный профиль с проверкой сертификата.|请使用启用了证书验证的加密配置。
    The network engine closed during setup.|Сетевой процесс остановился при запуске.|网络进程在设置过程中退出。
    Socket access unavailable.|Нет доступа к сетевому сокету.|无法访问网络套接字。
    The routing engine rejected these rules. Check the addresses and app paths.|Не удалось применить правила. Проверьте адреса и пути к приложениям.|分流规则无效。请检查地址和应用路径。
    The engine rejected this profile. Check the link, credentials and transport.|Профиль отклонён. Проверьте ссылку, данные доступа и транспорт.|配置未被接受。请检查链接、凭据和传输方式。
    Apply and reconnect|Переподключить|应用并重新连接
    Applying will reconnect Cove.|При применении Cove переподключится.|应用后 Cove 将重新连接。
    """
  return Dictionary(
    uniqueKeysWithValues: data.split(separator: "\n").map { line in
      let parts = line.split(separator: "|").map(String.init)
      return (parts[0], parts)
    })
}()
func L(_ text: String) -> String {
  let language = UserDefaults.standard.string(forKey: "language")
  if text.hasPrefix("Provider denied access (HTTP "),
    let status = text.split(separator: " ").dropFirst(4).first
  {
    if language == "ru" {
      return "Провайдер отказал в доступе (HTTP " + String(status)
        + " Проверьте ссылку и лимит устройств."
    }
    if language == "zh-Hans" { return "服务商拒绝了访问请求。请检查订阅链接和设备数量限制。" }
  }
  if text.hasPrefix("Local port "), let port = text.split(separator: " ").dropFirst(2).first {
    if language == "ru" {
      return "Порт " + port + " занят. Выберите другой или отключите другой прокси."
    }
    if language == "zh-Hans" { return "端口 " + port + " 不可用。请更换端口或关闭其他代理。" }
  }
  return strings[text]?[language == "ru" ? 1 : language == "zh-Hans" ? 2 : 0] ?? text
}

extension Rules {
  var routingSummary: String {
    let policyLabel: String
    if locked {
      policyLabel = L("Kill switch")
    } else if policy == .only {
      policyLabel = L("Proxy only")
    } else if !apps.isEmpty || !terms.isEmpty {
      policyLabel = L("Bypass")
    } else {
      policyLabel = L(local ? "Bypass LAN" : "All traffic")
    }
    return L(mode.rawValue) + " · " + policyLabel
  }
}
