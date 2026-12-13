const POLL_INTERVAL_MS = 5000;
const BUCKET_COUNT = 12;
if (new URLSearchParams(window.location.search).has('demo')) {
  window.history.replaceState(null, '', window.location.pathname);
}

const translations = {
  zh: {
    documentTitle: 'Port Atlas · 本机端口态势',
    overviewKicker: '全部 65,536 个端口 · 12 个固定区段',
    pageTitle: '本机端口全景',
    activeEndpoints: '活动端点',
    listeningPortsLabel: '监听端口',
    occupiedPorts: '占用端口',
    establishedConnections: '已建立连接',
    newConnectionRate: '新连接频率',
    signals: '观察信号',
    observationKicker: '本机规则筛选 · 实时状态',
    filteredSignals: '经规则筛选',
    portRanges: '十二个固定端口区段',
    listening: '监听',
    connected: '连接',
    rangeDescription: '0–1023 保留 IANA 常用端口语义，49152–65535 动态端口等分为四个区段。',
    exposureOverview: '外部监听概况',
    exposureOverviewHint: '概括面向其他设备可连接的端点，技术明细留在区段弹窗中。',
    exposureSystem: '系统服务',
    exposureApplication: '应用软件',
    exposureUnknown: '未识别',
    exposureNone: '当前没有检测到面向其他设备的监听。',
    exposureNormal: '外部监听主要来自系统服务和已识别应用。',
    exposureNeedsReview: '有 {count} 个外部监听到的应用信息不足，建议查看详情。',
    thresholdLabel: '观察阈值',
    thresholdPrecision: '低噪声',
    thresholdBalanced: '平衡',
    thresholdRecall: '高覆盖',
    thresholdPrecisionHint: '优先减少误报，适合长时间后台观察。',
    thresholdBalancedHint: '兼顾日常使用中的查准率与召回率。',
    thresholdRecallHint: '扩大观察范围，适合排障和安全核查。',
    thresholdSwitchFailed: '阈值切换失败，请稍后重试。',
    historyLabel: '本地端口历史',
    historyLoading: '正在读取记录状态',
    historyEnabled: '正在记录应用与端口使用历史',
    historyDisabled: '已停止记录，现有文件不会继续更新',
    historyPaused: '观察已暂停，端口历史保持不变',
    historyCleared: '观察已清除，端口历史为空',
    historyOpenFolder: '打开记录目录',
    historyPathLabel: '记录文件',
    historyApplications: '{apps} 个应用 · {ports} 个端口记录',
    historyRevealFailed: '无法打开端口历史目录。',
    filterRules: '观察信号如何筛选',
    filterRulesText: '信号按应用身份、绑定范围、端口语义、进程类别和历史变化综合评分；切换阈值不会丢失已观察到的候选。',
    portSegment: '端口区段',
    bucketSignals: '本区段观察信号',
    bucketSignalsHint: '橙色为留意，红色为高风险',
    allActivePorts: '全部活动端口',
    port: '端口',
    protocolState: '协议 / 状态',
    applicationProcess: '应用 / 进程',
    endpoints: '端点',
    new60: '60 秒新增',
    noActivePorts: '此区段当前没有活动端点。',
    connectionInfo: '连接信息',
    riskHighlightHint: '红色背景为需要核对的信息',
    relatedEndpoints: '相关端点',
    viewSegment: '查看所属区段',
    closePortDetails: '关闭端口明细',
    closeSignalDetails: '关闭观察信号详情',
    buildingBaseline: '正在建立观察基线',
    buildingBaselineHint: '首次采样完成后显示经过筛选的状态变化。',
    noSignals: '当前没有需要显示的状态变化',
    noSignalsHint: '系统会持续检查新增外部监听和显著连接增长。',
    pausedEmptyHint: '观察已暂停，当前结果保持不变。选择“保持观察”即可继续。',
    stoppedEmptyHint: '观察与端口历史已清除。选择“保持观察”可重新建立基线。',
    useLight: '浅色',
    useDark: '深色',
    switchTheme: '切换明暗主题',
    switchLanguage: '切换语言',
    live: '实时观察中',
    refreshing: '刷新观察中',
    establishing: '正在建立观察',
    disconnected: '连接中断，正在重试',
    paused: '观察已暂停',
    stopped: '观察已清除',
    pause: '暂停观察',
    resume: '继续观察',
    listeningPorts: '{count} 个监听端口',
    newIn60: '最近 60 秒新增 {count}',
    sampleCost: '采样耗时 {ms} ms',
    updatedAt: '更新于 {time}',
    sample: '样本 #{count} · {time}',
    waitingFirst: '等待第一次采样',
    rateUnit: '/ 分',
    perMinute: '{rate} / 分',
    endpointsUnit: '端点',
    calculating: '计算区段中',
    cardAria: '端口 {start} 到 {end}，占用 {ports} 个端口，{endpoints} 个端点，新增频率 {rate} 次每分钟',
    justNow: '刚刚',
    secondsAgo: '{count} 秒前',
    minutesAgo: '{count} 分钟前',
    hoursAgo: '{count} 小时前',
    highRisk: '高风险',
    watch: '留意',
    highRiskObservation: '高风险观察',
    generalObservation: '一般观察',
    riskBasis: '筛选依据',
    application: '应用',
    process: '进程',
    executablePath: '可执行文件',
    unknownApplication: '未知应用',
    unknownProcess: '未知进程',
    cannotDetermine: '无法确定',
    localPort: '本地端口',
    bindAddress: '绑定地址',
    remoteEndpoint: '远程端点',
    noFixedRemote: '无固定远程端点',
    relatedEndpointsCount: '当前共 {count} 条',
    noRelatedEndpoints: '该端口当前没有其他活动端点。',
    segmentPorts: '{size} 个端口空间',
    coverage: '占用率 {value}',
    activePortsCount: '{count} 个活动端口',
    signalCount: '{count} 个观察信号',
    scrollHint: '端口按编号升序排列，本区段共 {count} 项；可上下滚动查看全部。',
    loadingPortDetails: '正在读取此区段的端口明细…',
    portDetailLoadFailed: '端口明细读取失败，请关闭后重试。',
    activeEndpointsMetric: '活动端点',
    occupiedPortsMetric: '占用端口',
    tcpListeningMetric: 'TCP 监听',
    udpEndpointsMetric: 'UDP 端点',
    rateMetric: '新增频率',
    newExternalListener: '新增外部监听 {protocol}:{port}',
    newLocalListener: '新增本机监听 {protocol}:{port}',
    connectionRising: '端口 {port} 连接数上升',
    ruleKnownApplication: '新增外部监听，但应用信息可识别，作为一般观察项。',
    ruleUnrecognized: '无法识别应用的新增外部监听需要优先核查。',
    ruleNonSystemPrivileged: '非系统进程新占用特权端口，需要优先核对。',
    ruleConnectionSurge: '该信号经过至少 12 次历史采样，并显著超过所在区段的中位数。',
    ruleServiceMismatch: '进程身份与常见服务端口不匹配，可能属于误配置、端口冲突或异常复用。',
    ruleSensitiveService: '数据库、远程管理或代理隧道类服务可扩大攻击面，建议确认访问控制。',
    ruleUnknownLoopback: '未知应用仅在本机监听；高覆盖模式会保留为低风险候选。',
    ruleSystemImpersonation: '进程名与系统服务相似，但可执行文件路径不可信，需要优先核对来源。',
    ruleUncommonApplicationPort: '应用开始使用此前未记录过的端口，需要结合应用更新、配置变化和来源进行核对。',
    riskWildcard: '绑定所有网络接口',
    riskNonLoopback: '绑定非回环地址',
    riskPrivileged: '使用特权端口 0–1023',
    riskDynamic: '使用动态端口',
    riskHighPort: '使用常见高位端口',
    riskUnrecognized: '无法确认具体应用',
    riskNonSystem: '非系统进程',
    riskConnectionSurge: '端点数量显著高于历史中位数',
    riskEndpointDelta: '端点数量明显增加',
    riskFrequency: '当前使用频率较高',
    riskKnownExternal: '已识别应用新增外部监听',
    riskMediumIdentity: '应用名称仅由产品或文件描述推断',
    riskServiceMismatch: '进程与常见服务端口不匹配',
    riskServiceMatch: '进程与常见服务端口匹配',
    riskSensitiveService: '数据库、远程管理或代理隧道提供外部访问',
    riskDeveloperPort: '使用开发或调试常用端口',
    riskRemoteAdminPort: '使用远程管理常用端口',
    riskProxyPort: '使用代理或隧道常用端口',
    riskSuspiciousPort: '使用常见的非标准或滥用端口',
    riskDeveloperProcess: '开发运行时或调试工具',
    riskPeerToPeer: '对等网络进程',
    riskLoopbackUnknown: '未知应用仅在本机监听',
    riskSystemServiceMatch: '系统进程与服务端口匹配',
    riskSystemImpersonation: '系统进程名与可执行文件路径不一致',
    riskHistoryNewApplication: '应用首次出现在端口历史中',
    riskHistoryUnknownApplication: '历史记录中首次出现且身份无法确认',
    riskHistoryUncommonPort: '应用使用了历史中未出现的端口',
    riskHistoryNewGlobalPort: '该协议端口首次进入全局历史',
    riskHistoryRapidPortChurn: '应用近期快速轮换多个新监听端口',
    scoreLabel: '风险评估',
    identitySource: '名称来源',
    identityConfidence: '身份可信度',
    confidenceHigh: '高',
    confidenceMedium: '中',
    confidenceLow: '低',
    confidenceNone: '未知',
    scoreValue: '{score} / 100',
    sourceAlias: '精确应用别名',
    sourceFamily: '软件家族识别',
    sourceProduct: '产品信息',
    sourceDescription: '文件描述',
    sourceProcess: '进程名',
    sourceUnknown: '未知',
    allIpv4: '0.0.0.0（所有 IPv4 接口）',
    allIpv6: '[::]（所有 IPv6 接口）',
    localIpv4: '127.0.0.1（仅本机）',
    localIpv6: '[::1]（仅本机）',
    surgeDetail: '该端口当前 {count} 个端点，连接数显著超过历史水平',
    loadFailure: '未能读取最新端口快照；服务恢复后会自动继续。',
    noAlert: '无'
  },
  en: {
    documentTitle: 'Port Atlas · Local Port Monitor',
    overviewKicker: 'All 65,536 ports · 12 fixed ranges',
    pageTitle: 'Local port overview',
    activeEndpoints: 'Active endpoints',
    listeningPortsLabel: 'Listening ports',
    occupiedPorts: 'Used ports',
    establishedConnections: 'Established',
    newConnectionRate: 'New connections',
    signals: 'Watch signals',
    observationKicker: 'Local rule filtering · live state',
    filteredSignals: 'Rule-filtered',
    portRanges: 'Twelve fixed port ranges',
    listening: 'Listening',
    connected: 'Connected',
    rangeDescription: 'IANA well-known ports are kept together, and the dynamic range is split into four equal segments.',
    exposureOverview: 'External exposure',
    exposureOverviewHint: 'A summary of endpoints reachable from other devices. Technical details stay in segment dialogs.',
    exposureSystem: 'System services',
    exposureApplication: 'Applications',
    exposureUnknown: 'Unrecognized',
    exposureNone: 'No externally reachable listeners were detected.',
    exposureNormal: 'External listeners mainly belong to system services and recognized applications.',
    exposureNeedsReview: '{count} external listeners lack reliable application information.',
    thresholdLabel: 'Observation threshold',
    thresholdPrecision: 'Low noise',
    thresholdBalanced: 'Balanced',
    thresholdRecall: 'High coverage',
    thresholdPrecisionHint: 'Prioritizes fewer false positives for long-running background monitoring.',
    thresholdBalancedHint: 'Balances precision and recall for everyday monitoring.',
    thresholdRecallHint: 'Broadens detection for troubleshooting and security review.',
    thresholdSwitchFailed: 'Could not change the threshold. Try again.',
    historyLabel: 'Local port history',
    historyLoading: 'Reading recording status',
    historyEnabled: 'Recording application-port history',
    historyDisabled: 'Recording stopped; the existing file will not be updated',
    historyPaused: 'Observation paused; port history is unchanged',
    historyCleared: 'Observation cleared; port history is empty',
    historyOpenFolder: 'Open folder',
    historyPathLabel: 'History file',
    historyApplications: '{apps} applications · {ports} port records',
    historyRevealFailed: 'Could not open the port-history folder.',
    filterRules: 'How watch signals are filtered',
    filterRulesText: 'Signals are scored from identity, exposure, port semantics, process class, and history. Switching thresholds does not discard observed candidates.',
    portSegment: 'Port segment',
    bucketSignals: 'Signals in this segment',
    bucketSignalsHint: 'Amber needs attention; red is high risk',
    allActivePorts: 'All active ports',
    port: 'Port',
    protocolState: 'Protocol / state',
    applicationProcess: 'Application / process',
    endpoints: 'Endpoints',
    new60: 'New in 60s',
    noActivePorts: 'No active endpoints in this segment.',
    connectionInfo: 'Connection information',
    riskHighlightHint: 'Red fields require verification',
    relatedEndpoints: 'Related endpoints',
    viewSegment: 'View segment',
    closePortDetails: 'Close port details',
    closeSignalDetails: 'Close watch signal details',
    buildingBaseline: 'Building observation baseline',
    buildingBaselineHint: 'Filtered changes will appear after the first sample.',
    noSignals: 'No state changes need attention',
    noSignalsHint: 'The monitor continues checking new external listeners and significant growth.',
    pausedEmptyHint: 'Observation is paused. Select Keep observing to continue.',
    stoppedEmptyHint: 'Observation data and port history were cleared. Select Keep observing to rebuild the baseline.',
    useLight: 'Light',
    useDark: 'Dark',
    switchTheme: 'Toggle theme',
    switchLanguage: 'Switch language',
    live: 'Live',
    refreshing: 'Refreshing',
    establishing: 'Starting monitor',
    disconnected: 'Disconnected · retrying',
    paused: 'Monitoring paused',
    stopped: 'Observation cleared',
    pause: 'Pause',
    resume: 'Resume',
    listeningPorts: '{count} listening',
    newIn60: '{count} in the last 60s',
    sampleCost: 'Sample {ms} ms',
    updatedAt: 'Updated {time}',
    sample: 'Sample #{count} · {time}',
    waitingFirst: 'Waiting for the first sample',
    rateUnit: '/ min',
    perMinute: '{rate} / min',
    endpointsUnit: 'endpoints',
    calculating: 'Calculating',
    cardAria: 'Ports {start} to {end}: {ports} used ports, {endpoints} endpoints, {rate} new connections per minute',
    justNow: 'just now',
    secondsAgo: '{count}s ago',
    minutesAgo: '{count}m ago',
    hoursAgo: '{count}h ago',
    highRisk: 'High risk',
    watch: 'Watch',
    highRiskObservation: 'High-risk observation',
    generalObservation: 'General observation',
    riskBasis: 'Why this was shown',
    application: 'Application',
    process: 'Process',
    executablePath: 'Executable',
    unknownApplication: 'Unknown application',
    unknownProcess: 'Unknown process',
    cannotDetermine: 'Unavailable',
    localPort: 'Local port',
    bindAddress: 'Bind address',
    remoteEndpoint: 'Remote endpoint',
    noFixedRemote: 'No fixed remote endpoint',
    relatedEndpointsCount: '{count} related',
    noRelatedEndpoints: 'No other active endpoints on this port.',
    segmentPorts: '{size} port numbers',
    coverage: '{value} occupied',
    activePortsCount: '{count} active ports',
    signalCount: '{count} watch signals',
    scrollHint: 'Ports are sorted by number. {count} items; scroll to view all.',
    loadingPortDetails: 'Loading port details for this segment…',
    portDetailLoadFailed: 'Could not load port details. Close and retry.',
    activeEndpointsMetric: 'Active endpoints',
    occupiedPortsMetric: 'Used ports',
    tcpListeningMetric: 'TCP listeners',
    udpEndpointsMetric: 'UDP endpoints',
    rateMetric: 'New rate',
    newExternalListener: 'New external listener {protocol}:{port}',
    newLocalListener: 'New local listener {protocol}:{port}',
    connectionRising: 'Connections rising on port {port}',
    ruleKnownApplication: 'A new external listener belongs to a recognizable application and is treated as a general observation.',
    ruleUnrecognized: 'A new external listener with an unrecognized application requires priority review.',
    ruleNonSystemPrivileged: 'A non-system process is using a privileged port and should be verified.',
    ruleConnectionSurge: 'This signal requires at least 12 historical samples and significant growth above the segment median.',
    ruleServiceMismatch: 'The process identity does not match the common service port, which may indicate misconfiguration, a port conflict, or abnormal reuse.',
    ruleSensitiveService: 'Database or remote-administration services can increase attack surface. Verify access controls.',
    ruleUnknownLoopback: 'An unknown application listens only on loopback and is retained as a low-risk candidate in high-coverage mode.',
    ruleSystemImpersonation: 'The process name resembles a system service, but its executable path is not trusted and should be verified.',
    ruleUncommonApplicationPort: 'The application started using a port not previously recorded for it. Review updates, configuration changes and source.',
    riskWildcard: 'Bound to all network interfaces',
    riskNonLoopback: 'Bound to a non-loopback address',
    riskPrivileged: 'Privileged port 0–1023',
    riskDynamic: 'Dynamic port',
    riskHighPort: 'Common high port',
    riskUnrecognized: 'Application could not be identified',
    riskNonSystem: 'Non-system process',
    riskConnectionSurge: 'Endpoint count far above historical median',
    riskEndpointDelta: 'Significant endpoint increase',
    riskFrequency: 'High current connection rate',
    riskKnownExternal: 'Recognized application opened an external listener',
    riskMediumIdentity: 'Application name inferred only from product or file metadata',
    riskServiceMismatch: 'Process does not match the common service port',
    riskServiceMatch: 'Process matches the common service port',
    riskSensitiveService: 'Database or remote administration is externally reachable',
    riskDeveloperPort: 'Common development or debugging port',
    riskRemoteAdminPort: 'Common remote administration port',
    riskProxyPort: 'Common proxy port',
    riskSuspiciousPort: 'Common non-standard or abused port',
    riskDeveloperProcess: 'Development runtime or debugging tool',
    riskPeerToPeer: 'Peer-to-peer process',
    riskLoopbackUnknown: 'Unknown application listens on loopback only',
    riskSystemServiceMatch: 'System process matches the service port',
    riskSystemImpersonation: 'System-like process name does not match its executable path',
    riskHistoryNewApplication: 'Application first observed in port history',
    riskHistoryUnknownApplication: 'First observation with an unidentified application',
    riskHistoryUncommonPort: 'Application used a port absent from its history',
    riskHistoryNewGlobalPort: 'Protocol/port first observed globally',
    riskHistoryRapidPortChurn: 'Application recently rotated through multiple new listener ports',
    scoreLabel: 'Risk score',
    identitySource: 'Identity source',
    identityConfidence: 'Identity confidence',
    confidenceHigh: 'High',
    confidenceMedium: 'Medium',
    confidenceLow: 'Low',
    confidenceNone: 'Unknown',
    scoreValue: '{score} / 100',
    sourceAlias: 'Exact application alias',
    sourceFamily: 'Software family',
    sourceProduct: 'Product metadata',
    sourceDescription: 'File description',
    sourceProcess: 'Process name',
    sourceUnknown: 'Unknown',
    allIpv4: '0.0.0.0 (all IPv4 interfaces)',
    allIpv6: '[::] (all IPv6 interfaces)',
    localIpv4: '127.0.0.1 (local only)',
    localIpv6: '[::1] (local only)',
    surgeDetail: 'This port currently has {count} endpoints, well above its historical level',
    loadFailure: 'Could not load a fresh snapshot. It will retry automatically.',
    noAlert: 'None'
  }
};

const applicationNamesEn = {
  '未知应用': 'Unknown application',
  '系统网络栈': 'System network stack',
  'Port Atlas 本地服务': 'Port Atlas local service',
  'Windows 系统': 'Windows System',
  'Windows 系统空闲进程': 'Windows System Idle Process',
  'Windows 服务宿主': 'Windows Service Host',
  'Windows 服务控制管理器': 'Windows Service Control Manager',
  'Windows 文件资源管理器': 'Windows File Explorer',
  'Windows 本地安全机构': 'Windows Local Security Authority',
  'Windows 启动应用程序': 'Windows Startup Application',
  'Windows 登录应用程序': 'Windows Logon Application',
  'Windows 客户端/服务器运行时': 'Windows Client/Server Runtime',
  'Windows 会话管理器': 'Windows Session Manager',
  'Windows 桌面窗口管理器': 'Windows Desktop Window Manager',
  'Windows 音频设备隔离': 'Windows Audio Device Isolation',
  'Windows 打印后台处理程序': 'Windows Print Spooler',
  'Windows 搜索': 'Windows Search',
  'Windows Shell 体验': 'Windows Shell Experience',
  'Windows 开始菜单': 'Windows Start Menu',
  'Windows 字体驱动宿主': 'Windows Font Driver Host',
  'Windows COM 代理': 'Windows COM Surrogate',
  'Windows 应用权限代理': 'Windows Runtime Broker',
  'Windows Shell 基础设施': 'Windows Shell Infrastructure',
  'Windows 文本输入服务': 'Windows Text Input Service',
  'Windows 任务宿主': 'Windows Task Host',
  'Windows 任务管理器': 'Windows Task Manager',
  'Windows 搜索协议宿主': 'Windows Search Protocol Host',
  'Windows 搜索筛选器宿主': 'Windows Search Filter Host',
  'Windows 安全中心': 'Windows Security',
  'Windows 安全中心托盘': 'Windows Security Tray',
  'Windows 控制台窗口宿主': 'Windows Console Window Host',
  'Windows PowerShell': 'Windows PowerShell',
  '命令提示符': 'Command Prompt',
  '微信': 'WeChat',
  '钉钉': 'DingTalk',
  'WPS 表格': 'WPS Spreadsheets',
  'WPS 演示': 'WPS Presentation',
  'WPS Office 云同步': 'WPS Office Cloud Sync',
  'WPS Office': 'WPS Office',
  'Microsoft Office 更新服务': 'Microsoft Office Updater',
  'Microsoft Defender 防病毒': 'Microsoft Defender Antivirus',
  'Microsoft Defender 核心服务': 'Microsoft Defender Core Service',
  '火绒安全': 'Huorong Security',
  '火绒安全服务': 'Huorong Security Service',
  '360 安全浏览器': '360 Secure Browser'
};

const currentLanguage = 'zh';
const currentTheme = 'dark';
let numberFormat = new Intl.NumberFormat(currentLanguage === 'zh' ? 'zh-CN' : 'en-US');
let currentLiveMode = 'loading';
let currentLiveLabelKey = 'establishing';
const cardElements = new Map();
let snapshot = null;
let monitorState = 'active';
let timerId = null;
let selectedBucketId = null;
let selectedBucketDetail = null;
let bucketDetailController = null;
let selectedSignalId = null;
let selectedExposureCategory = null;
let requestInFlight = false;
let currentRequestController = null;
let sessionResetRequired = false;
let sessionResetPromise = null;
let historyResetRequired = false;
let historyResetPromise = null;
let selectedThreshold = 'balanced';
let thresholdRequestInFlight = false;
let historyEnabled = true;
let historyRequestInFlight = false;
let currentHistorySummary = null;

const elements = {
  liveState: document.getElementById('liveState'),
  liveLabel: document.getElementById('liveLabel'),
  monitorSwitch: document.getElementById('monitorSwitch'),
  heroMeta: document.getElementById('heroMeta'),
  endpointCount: document.getElementById('endpointCount'),
  listeningPortsCount: document.getElementById('listeningPortsCount'),
  occupiedPorts: document.getElementById('occupiedPorts'),
  establishedCount: document.getElementById('establishedCount'),
  newRate: document.getElementById('newRate'),
  rateUnit: document.getElementById('rateUnit'),
  sectorGrid: document.getElementById('sectorGrid'),
  signalCount: document.getElementById('signalCount'),
  thresholdSwitch: document.getElementById('thresholdSwitch'),
  thresholdHint: document.getElementById('thresholdHint'),
  historyStatus: document.getElementById('historyStatus'),
  historyCount: document.getElementById('historyCount'),
  historyPath: document.getElementById('historyPath'),
  historyReveal: document.getElementById('historyReveal'),
  signalList: document.getElementById('signalList'),
  exposureCount: document.getElementById('exposureCount'),
  exposureSummary: document.getElementById('exposureSummary'),
  exposureFocus: document.getElementById('exposureFocus'),
  detailDialog: document.getElementById('detailDialog'),
  detailClose: document.getElementById('detailClose'),
  detailTitle: document.getElementById('detailTitle'),
  detailSubtitle: document.getElementById('detailSubtitle'),
  detailMetrics: document.getElementById('detailMetrics'),
  detailRows: document.getElementById('detailRows'),
  detailEmpty: document.getElementById('detailEmpty'),
  detailHint: document.getElementById('detailHint'),
  detailTableWrap: document.getElementById('detailTableWrap'),
  bucketSignals: document.getElementById('bucketSignals'),
  bucketSignalList: document.getElementById('bucketSignalList'),
  signalDialog: document.getElementById('signalDialog'),
  signalClose: document.getElementById('signalClose'),
  signalSeverity: document.getElementById('signalSeverity'),
  signalTitle: document.getElementById('signalTitle'),
  signalDetail: document.getElementById('signalDetail'),
  signalRule: document.getElementById('signalRule'),
  signalFacts: document.getElementById('signalFacts'),
  signalEndpoints: document.getElementById('signalEndpoints'),
  signalEndpointCount: document.getElementById('signalEndpointCount'),
  signalBucketButton: document.getElementById('signalBucketButton'),
  exposureDialog: document.getElementById('exposureDialog'),
  exposureDialogClose: document.getElementById('exposureDialogClose'),
  exposureDialogKind: document.getElementById('exposureDialogKind'),
  exposureDialogTitle: document.getElementById('exposureDialogTitle'),
  exposureDialogSummary: document.getElementById('exposureDialogSummary'),
  exposureDialogNote: document.getElementById('exposureDialogNote'),
  exposureDialogList: document.getElementById('exposureDialogList')
};

function t(key, values = {}) {
  const template = translations[currentLanguage]?.[key] ?? translations.zh[key] ?? key;
  return String(template).replace(/\{(\w+)\}/g, (_, name) => (
    Object.prototype.hasOwnProperty.call(values, name) ? String(values[name]) : `{${name}}`
  ));
}

function localizeApplication(value) {
  if (!value) {
    return t('unknownApplication');
  }
  if (value === '未知应用') {
    return t('unknownApplication');
  }
  return currentLanguage === 'en' ? (applicationNamesEn[value] || value) : value;
}

function localizeIdentitySource(value) {
  const keys = {
    alias: 'sourceAlias',
    'software-family': 'sourceFamily',
    product: 'sourceProduct',
    description: 'sourceDescription',
    process: 'sourceProcess',
    unknown: 'sourceUnknown'
  };
  return t(keys[value] || 'sourceUnknown');
}

function localizeIdentityConfidence(value) {
  const keys = {
    high: 'confidenceHigh',
    medium: 'confidenceMedium',
    low: 'confidenceLow',
    none: 'confidenceNone'
  };
  return t(keys[value] || 'confidenceNone');
}

function applyTheme() {
  document.body.dataset.theme = 'dark';
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', '#090e11');
}

function applyStaticLanguage() {
  document.documentElement.lang = 'zh-CN';
  document.title = t('documentTitle');
  document.querySelectorAll('[data-i18n]').forEach((element) => {
    const key = element.dataset.i18n;
    if (key) {
      element.textContent = t(key);
    }
  });
  elements.liveLabel.textContent = t(currentLiveLabelKey);
  elements.rateUnit.textContent = t('rateUnit');
  applyThresholdState(selectedThreshold);
  applyHistoryState(currentHistorySummary);
  elements.detailClose.setAttribute('aria-label', t('closePortDetails'));
  elements.signalClose.setAttribute('aria-label', t('closeSignalDetails'));
}

function formatNumber(value) {
  return numberFormat.format(Number(value || 0));
}

function formatRate(value) {
  const numeric = Number(value || 0);
  if (numeric > 0 && numeric < 10) {
    return numeric.toFixed(1);
  }
  return numberFormat.format(Math.round(numeric));
}

function formatCoverage(value) {
  const numeric = Number(value || 0);
  if (numeric === 0) {
    return '0%';
  }
  if (numeric < 0.1) {
    return '<0.1%';
  }
  if (numeric < 1) {
    return `${numeric.toFixed(1)}%`;
  }
  return `${numeric.toFixed(numeric < 10 ? 1 : 0)}%`;
}

function timeAgo(value) {
  const timestamp = Date.parse(value);
  if (!Number.isFinite(timestamp)) {
    return t('justNow');
  }
  const seconds = Math.max(0, Math.round((Date.now() - timestamp) / 1000));
  if (seconds < 15) {
    return t('justNow');
  }
  if (seconds < 60) {
    return t('secondsAgo', { count: seconds });
  }
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) {
    return t('minutesAgo', { count: minutes });
  }
  return t('hoursAgo', { count: Math.floor(minutes / 60) });
}

function formatClock(value) {
  const timestamp = new Date(value);
  if (Number.isNaN(timestamp.getTime())) {
    return t('waitingFirst');
  }
  return timestamp.toLocaleTimeString(currentLanguage === 'zh' ? 'zh-CN' : 'en-US', {
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hour12: false
  });
}

const riskTranslationKeys = {
  wildcard_bind: 'riskWildcard',
  non_loopback_bind: 'riskNonLoopback',
  privileged_port: 'riskPrivileged',
  dynamic_port: 'riskDynamic',
  high_port: 'riskHighPort',
  unrecognized_application: 'riskUnrecognized',
  non_system_process: 'riskNonSystem',
  connection_surge: 'riskConnectionSurge',
  endpoint_delta: 'riskEndpointDelta',
  frequency: 'riskFrequency',
  known_external: 'riskKnownExternal',
  medium_identity_confidence: 'riskMediumIdentity',
  service_port_mismatch: 'riskServiceMismatch',
  service_port_match: 'riskServiceMatch',
  sensitive_external_service: 'riskSensitiveService',
  developer_port: 'riskDeveloperPort',
  remote_admin_port: 'riskRemoteAdminPort',
  proxy_port: 'riskProxyPort',
  suspicious_port: 'riskSuspiciousPort',
  developer_process: 'riskDeveloperProcess',
  peer_to_peer_process: 'riskPeerToPeer',
  loopback_unknown: 'riskLoopbackUnknown',
  system_service_match: 'riskSystemServiceMatch',
  system_process_impersonation: 'riskSystemImpersonation',
  history_new_application: 'riskHistoryNewApplication',
  history_new_unknown_application: 'riskHistoryUnknownApplication',
  history_uncommon_application_port: 'riskHistoryUncommonPort',
  history_new_global_port: 'riskHistoryNewGlobalPort',
  history_rapid_port_churn: 'riskHistoryRapidPortChurn'
};

function localizedRiskFactors(alert) {
  const codes = Array.isArray(alert.RiskCodes) ? alert.RiskCodes : [];
  if (codes.length > 0) {
    return codes.map((code) => t(riskTranslationKeys[code] || code));
  }
  return Array.isArray(alert.RiskFactors) ? alert.RiskFactors : [];
}

function localizedAlertTitle(alert) {
  if (alert.Kind === 'new_listener') {
    if (alert.LocalAddress === '127.0.0.1' || alert.LocalAddress === '::1' || /^127\./.test(alert.LocalAddress || '')) {
      return t('newLocalListener', { protocol: alert.Protocol, port: alert.Port });
    }
    return t('newExternalListener', { protocol: alert.Protocol, port: alert.Port });
  }
  if (alert.Kind === 'connection_surge') {
    return t('connectionRising', { port: alert.Port });
  }
  return alert.Title || t('signals');
}

function localizedAlertDetail(alert) {
  if (alert.Kind === 'connection_surge') {
    return t('surgeDetail', {
      count: formatNumber(alert.EndpointCount || 0),
      portCount: formatNumber(alert.PortEndpointCount || alert.EndpointCount || 0)
    });
  }
  const application = localizeApplication(alert.Application);
  return [
    displayAddress(alert.LocalAddress),
    `${application} · ${alert.ProcessName || t('unknownProcess')} · PID ${alert.ProcessId || '—'}`
  ].join('  ·  ');
}

function localizedAlertRule(alert) {
  const ruleKeys = {
    unrecognized_external: 'ruleUnrecognized',
    non_system_privileged: 'ruleNonSystemPrivileged',
    known_application_external: 'ruleKnownApplication',
    connection_surge: 'ruleConnectionSurge',
    service_port_mismatch: 'ruleServiceMismatch',
    sensitive_external_service: 'ruleSensitiveService',
    unknown_loopback: 'ruleUnknownLoopback',
    system_process_impersonation: 'ruleSystemImpersonation',
    uncommon_application_port: 'ruleUncommonApplicationPort'
  };
  if (ruleKeys[alert.RuleCode]) {
    return t(ruleKeys[alert.RuleCode]);
  }
  return alert.Rule || t('filterRulesText');
}

function createCard(range, index) {
  const start = range?.[0];
  const end = range?.[1];
  const card = document.createElement('button');
  card.type = 'button';
  card.className = 'sector-card is-loading';
  card.dataset.bucketId = String(index + 1);
  card.dataset.severity = 'normal';
  card.innerHTML = `
    <span class="sector-head">
      <span class="sector-index">${String(index + 1).padStart(2, '0')}</span>
      <span class="sector-range">${Number.isFinite(start) ? `${formatNumber(start)}–${formatNumber(end)}` : t('calculating')}</span>
      <span class="signal-dot" aria-hidden="true"></span>
    </span>
    <span class="sector-primary">
      <span>
        <strong class="occupied-value">—</strong>
        <span class="occupied-label">${t('occupiedPorts')}</span>
      </span>
      <span class="coverage" aria-hidden="true"><span>0%</span></span>
    </span>
    <span class="sector-states">
      <span class="state-chip listen">${t('listening')} —</span>
      <span class="state-chip establish">${t('connected')} —</span>
      <span class="state-chip udp">UDP —</span>
    </span>
    <span class="sparkline" aria-hidden="true">
      ${Array.from({ length: 12 }, () => '<span class="spark-bar"></span>').join('')}
    </span>
    <span class="sector-foot">
      <span><strong>—</strong> <span class="endpoint-unit">${t('endpointsUnit')}</span></span>
      <span class="rate">— ${t('rateUnit')}</span>
    </span>
  `;
  card.addEventListener('click', () => openBucket(index + 1));
  elements.sectorGrid.appendChild(card);
  cardElements.set(index + 1, card);
}

function initializeCards() {
  Array.from({ length: BUCKET_COUNT }, (_, index) => createCard(null, index));
}

function setLiveState(mode, labelKey) {
  currentLiveMode = mode;
  currentLiveLabelKey = labelKey;
  elements.liveState.classList.remove('is-loading', 'is-error', 'is-paused', 'is-stopped');
  if (mode === 'loading') {
    elements.liveState.classList.add('is-loading');
  }
  if (mode === 'error') {
    elements.liveState.classList.add('is-error');
  }
  if (mode === 'paused') {
    elements.liveState.classList.add('is-paused');
  }
  if (mode === 'stopped') {
    elements.liveState.classList.add('is-stopped');
  }
  elements.liveLabel.textContent = t(labelKey);
}

function applyThresholdState(threshold, pending = false) {
  if (!['precision', 'balanced', 'recall'].includes(threshold)) {
    return;
  }
  selectedThreshold = threshold;
  elements.thresholdSwitch.dataset.threshold = threshold;
  elements.thresholdSwitch.querySelectorAll('[data-threshold]').forEach((button) => {
    const active = button.dataset.threshold === threshold;
    button.classList.toggle('is-active', active);
    button.setAttribute('aria-pressed', String(active));
    button.disabled = pending;
  });
  const hintKeys = {
    precision: 'thresholdPrecisionHint',
    balanced: 'thresholdBalancedHint',
    recall: 'thresholdRecallHint'
  };
  elements.thresholdHint.textContent = t(hintKeys[threshold]);
}

async function setObservationThreshold(threshold) {
  if (
    !['precision', 'balanced', 'recall'].includes(threshold) ||
    threshold === selectedThreshold ||
    thresholdRequestInFlight
  ) {
    return;
  }

  const previousThreshold = selectedThreshold;
  thresholdRequestInFlight = true;
  applyThresholdState(threshold, true);
  try {
    const response = await fetch(`/api/threshold?value=${encodeURIComponent(threshold)}`, {
      method: 'POST',
      cache: 'no-store'
    });
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }
    const result = await response.json();
    if (!result.ok) {
      throw new Error(result.error || 'Threshold update failed');
    }
    applyThresholdState(result.threshold);
    scheduleNextPoll(0);
  }
  catch (error) {
    console.error(error);
    applyThresholdState(previousThreshold);
    elements.thresholdHint.textContent = t('thresholdSwitchFailed');
  }
  finally {
    thresholdRequestInFlight = false;
    elements.thresholdSwitch.querySelectorAll('[data-threshold]').forEach((button) => {
      button.disabled = false;
    });
  }
}

function applyHistoryState(summary) {
  if (!summary || summary.historyEnabled === undefined) {
    return;
  }
  currentHistorySummary = summary;
  historyEnabled = Boolean(summary.historyEnabled);
  const statusKey = monitorState === 'stopped'
    ? 'historyCleared'
    : monitorState === 'paused'
      ? 'historyPaused'
      : historyEnabled
        ? 'historyEnabled'
        : 'historyDisabled';
  elements.historyStatus.textContent = t(statusKey);
  elements.historyCount.textContent = t('historyApplications', {
    apps: formatNumber(summary.historyApplicationCount || 0),
    ports: formatNumber(summary.historyPortCount || 0)
  });
  elements.historyPath.textContent = summary.historyFile || summary.historyFolder || '—';
}

async function revealHistoryFolder() {
  if (historyRequestInFlight) {
    return;
  }
  historyRequestInFlight = true;
  elements.historyReveal.disabled = true;
  try {
    const response = await fetch('/api/history/reveal', {
      method: 'POST',
      cache: 'no-store'
    });
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }
    const result = await response.json();
    if (!result.ok) {
      throw new Error(result.error || 'Reveal failed');
    }
  }
  catch (error) {
    console.error(error);
    elements.historyStatus.textContent = t('historyRevealFailed');
  }
  finally {
    historyRequestInFlight = false;
    elements.historyReveal.disabled = false;
  }
}

function renderSummary() {
  const summary = snapshot.summary;
  elements.endpointCount.textContent = formatNumber(summary.endpointCount);
  elements.listeningPortsCount.textContent = formatNumber(summary.listeningPorts);
  elements.occupiedPorts.textContent = formatNumber(summary.occupiedPorts);
  elements.establishedCount.textContent = formatNumber(summary.establishedConnections);
  elements.newRate.textContent = formatRate(summary.newConnectionsRate);
  if (summary.threshold && !thresholdRequestInFlight) {
    applyThresholdState(summary.threshold);
  }
  if (!historyRequestInFlight) {
    applyHistoryState(summary);
  }
  elements.heroMeta.textContent = [
    snapshot.host,
    snapshot.summary.platformName ? `平台 ${snapshot.summary.platformName}` : null,
    t('overviewKicker'),
    snapshot.summary.collector ? `采集 ${snapshot.summary.collector}` : null,
    t('sampleCost', { ms: formatNumber(snapshot.sampleDurationMs) }),
    t('updatedAt', { time: formatClock(snapshot.generatedAt) })
  ].filter(Boolean).join('  ·  ');
}

function renderBuckets() {
  const buckets = Array.isArray(snapshot.buckets) ? snapshot.buckets : [];
  const maxEndpoints = Math.max(1, ...buckets.map((bucket) => Number(bucket.EndpointCount || 0)));

  buckets.forEach((bucket) => {
    const card = cardElements.get(Number(bucket.Id));
    if (!card) {
      return;
    }

    const endpointCount = Number(bucket.EndpointCount || 0);
    const occupiedPorts = Number(bucket.OccupiedPorts || 0);
    const coverage = Number(bucket.Coverage || 0);
    const load = endpointCount > 0
      ? Math.min(1, Math.log1p(endpointCount) / Math.log1p(maxEndpoints))
      : 0;
    const spark = Array.isArray(bucket.Spark) ? bucket.Spark.map(Number) : [];
    const maxSpark = Math.max(1, ...spark);

    card.classList.remove('is-loading');
    card.classList.toggle('is-idle', endpointCount === 0);
    card.dataset.severity = bucket.Severity || 'normal';
    card.style.setProperty('--load', load.toFixed(3));
    card.style.setProperty('--coverage', Math.max(occupiedPorts > 0 ? 2 : 0, Math.min(100, coverage)).toFixed(2));

    card.querySelector('.sector-range').textContent = `${formatNumber(bucket.Start)}–${formatNumber(bucket.End)}`;
    card.querySelector('.occupied-value').textContent = formatNumber(occupiedPorts);
    card.querySelector('.occupied-label').textContent = t('occupiedPorts');
    card.querySelector('.coverage span').textContent = formatCoverage(coverage);
    const listenChip = card.querySelector('.state-chip.listen');
    const establishedChip = card.querySelector('.state-chip.establish');
    const udpChip = card.querySelector('.state-chip.udp');
    listenChip.textContent = `${t('listening')} ${formatNumber(bucket.Listening)}`;
    establishedChip.textContent = `${t('connected')} ${formatNumber(bucket.Established)}`;
    udpChip.textContent = `UDP ${formatNumber(bucket.Udp)}`;
    listenChip.hidden = Number(bucket.Listening || 0) === 0;
    establishedChip.hidden = Number(bucket.Established || 0) === 0;
    udpChip.hidden = Number(bucket.Udp || 0) === 0;
    card.querySelector('.sector-foot strong').textContent = formatNumber(endpointCount);
    card.querySelector('.endpoint-unit').textContent = t('endpointsUnit');
    card.querySelector('.sector-foot .rate').textContent = t('perMinute', {
      rate: formatRate(bucket.RatePerMinute)
    });

    const bars = card.querySelectorAll('.spark-bar');
    bars.forEach((bar, index) => {
      bar.style.setProperty('--spark', String(Math.min(1, (spark[index] || 0) / maxSpark)));
      bar.title = `${index * 5}–${(index + 1) * 5}s: ${formatNumber(spark[index] || 0)}`;
    });

    card.setAttribute('aria-label', t('cardAria', {
      start: formatNumber(bucket.Start),
      end: formatNumber(bucket.End),
      ports: formatNumber(occupiedPorts),
      endpoints: formatNumber(endpointCount),
      rate: formatRate(bucket.RatePerMinute)
    }));
  });
}

function createSignalItem(alert, origin = 'sidebar') {
  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'signal-item';
  button.dataset.severity = alert.Severity || 'notice';
  button.dataset.bucketId = String(alert.BucketId);

  const icon = document.createElement('span');
  icon.className = 'signal-icon';
  icon.setAttribute('aria-hidden', 'true');
  icon.textContent = alert.Severity === 'high' ? '!' : '△';

  const copy = document.createElement('span');
  copy.className = 'signal-copy';
  const titleRow = document.createElement('span');
  titleRow.className = 'signal-title-row';
  const title = document.createElement('strong');
  title.textContent = localizedAlertTitle(alert);
  const level = document.createElement('span');
  level.className = 'signal-level';
  const score = Number(alert.Score || 0);
  const severityLabel = alert.Severity === 'high' ? t('highRisk') : t('watch');
  level.textContent = score > 0 ? `${severityLabel} · ${score}` : severityLabel;
  const detail = document.createElement('span');
  detail.className = 'signal-description';
  detail.textContent = localizedAlertDetail(alert);
  titleRow.append(title, level);
  copy.append(titleRow, detail);

  const time = document.createElement('span');
  time.className = 'signal-time';
  time.textContent = timeAgo(alert.Time);

  button.append(icon, copy, time);
  button.addEventListener('click', () => {
    if (origin === 'bucket' && elements.detailDialog.open) {
      elements.detailDialog.close();
    }
    openSignal(alert);
  });
  return button;
}

function applyEmptySignalState(empty) {
  empty.dataset.monitorState = monitorState;
  const titleKey = {
    active: 'noSignals',
    paused: 'paused',
    stopped: 'stopped'
  }[monitorState] || 'noSignals';
  const hintKey = {
    active: 'noSignalsHint',
    paused: 'pausedEmptyHint',
    stopped: 'stoppedEmptyHint'
  }[monitorState] || 'noSignalsHint';
  empty.querySelector('strong').textContent = t(titleKey);
  empty.querySelector('span:last-child').textContent = t(hintKey);
}

function renderSignals() {
  const alerts = Array.isArray(snapshot.alerts) ? snapshot.alerts : [];
  elements.signalCount.textContent = formatNumber(snapshot.summary.alertCount);

  if (alerts.length === 0) {
    let empty = elements.signalList.querySelector('.empty-state');
    if (!empty) {
      empty = document.createElement('div');
      empty.className = 'empty-state';
      const orbit = document.createElement('span');
      orbit.className = 'empty-orbit';
      orbit.setAttribute('aria-hidden', 'true');
      const title = document.createElement('strong');
      const hint = document.createElement('span');
      empty.append(orbit, title, hint);
      elements.signalList.replaceChildren(empty);
    }
    applyEmptySignalState(empty);
    return;
  }

  elements.signalList.replaceChildren();
  alerts.slice(0, 6).forEach((alert) => {
    elements.signalList.appendChild(createSignalItem(alert));
  });
}

function renderExposures() {
  const exposures = Array.isArray(snapshot.exposures) ? snapshot.exposures : [];
  elements.exposureCount.textContent = formatNumber(snapshot.summary.exposureCount);
  elements.exposureSummary.replaceChildren();
  elements.exposureFocus.replaceChildren();

  const categories = [
    { key: 'system', count: snapshot.summary.exposureSystemCount || 0, label: t('exposureSystem'), warning: false },
    { key: 'application', count: snapshot.summary.exposureApplicationCount || 0, label: t('exposureApplication'), warning: false },
    { key: 'unknown', count: snapshot.summary.exposureUnknownCount || 0, label: t('exposureUnknown'), warning: true }
  ];
  categories.forEach((category) => {
    const card = document.createElement('button');
    card.type = 'button';
    card.className = 'exposure-category';
    card.classList.toggle('is-warning', category.warning && category.count > 0);
    card.setAttribute('aria-label', `${category.label}，${formatNumber(category.count)} 个，点击查看明细`);
    const value = document.createElement('strong');
    value.textContent = formatNumber(category.count);
    const label = document.createElement('span');
    label.textContent = category.label;
    card.append(value, label);
    card.addEventListener('click', () => openExposureDialog(category.key));
    elements.exposureSummary.appendChild(card);
  });

  exposures
    .filter((exposure) => exposure.Noteworthy)
    .slice(0, 3)
    .forEach((exposure) => {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'exposure-focus-item';
      const label = document.createElement('strong');
      label.textContent = localizeApplication(exposure.Application);
      const detail = document.createElement('span');
      detail.textContent = `${exposure.Protocol} ${exposure.Port}`;
      button.append(label, detail);
      button.addEventListener('click', () => openBucket(Number(exposure.BucketId)));
      elements.exposureFocus.appendChild(button);
    });
}

function metricElement(label, value) {
  const metric = document.createElement('div');
  metric.className = 'detail-metric';
  const labelElement = document.createElement('span');
  labelElement.textContent = label;
  const valueElement = document.createElement('strong');
  valueElement.textContent = value;
  metric.append(labelElement, valueElement);
  return metric;
}

function renderDetail() {
  if (selectedBucketId === null || !snapshot) {
    return;
  }

  const bucket = snapshot.buckets.find((item) => Number(item.Id) === Number(selectedBucketId));
  if (!bucket) {
    return;
  }

  const detailLoaded = (
    selectedBucketDetail &&
    Number(selectedBucketDetail.bucketId) === Number(selectedBucketId)
  );
  const ports = (detailLoaded && Array.isArray(selectedBucketDetail.ports)
    ? selectedBucketDetail.ports
    : [])
    .slice()
    .sort((left, right) => Number(left.Port) - Number(right.Port));
  const previousScrollTop = elements.detailTableWrap.scrollTop;

  elements.detailTitle.textContent = `${t('portSegment')} ${formatNumber(bucket.Start)}–${formatNumber(bucket.End)}`;
  elements.detailSubtitle.textContent = [
    t('segmentPorts', { size: formatNumber(bucket.RangeSize) }),
    t('coverage', { value: formatCoverage(bucket.Coverage) }),
    t('activePortsCount', { count: formatNumber(ports.length) }),
    t('signalCount', { count: formatNumber(bucket.AlertCount) })
  ].join('  ·  ');
  elements.detailHint.textContent = detailLoaded
    ? t('scrollHint', { count: formatNumber(ports.length) })
    : t('loadingPortDetails');

  elements.detailMetrics.replaceChildren(
    metricElement(t('activeEndpointsMetric'), formatNumber(bucket.EndpointCount)),
    metricElement(t('occupiedPortsMetric'), formatNumber(bucket.OccupiedPorts)),
    metricElement(t('tcpListeningMetric'), formatNumber(bucket.Listening)),
    metricElement(t('udpEndpointsMetric'), formatNumber(bucket.Udp)),
    metricElement(t('rateMetric'), t('perMinute', { rate: formatRate(bucket.RatePerMinute) }))
  );

  const bucketAlerts = (snapshot.alerts || []).filter((alert) => Number(alert.BucketId) === Number(bucket.Id));
  elements.bucketSignals.hidden = bucketAlerts.length === 0;
  elements.bucketSignalList.replaceChildren();
  bucketAlerts.slice(0, 4).forEach((alert) => {
    elements.bucketSignalList.appendChild(createSignalItem(alert, 'bucket'));
  });

  elements.detailRows.replaceChildren();
  elements.detailEmpty.hidden = !detailLoaded || ports.length > 0;

  ports.forEach((port) => {
    const row = document.createElement('tr');

    const portCell = document.createElement('td');
    const portValue = document.createElement('span');
    portValue.className = 'port-cell';
    portValue.textContent = port.Port;
    portCell.appendChild(portValue);
    if (port.Note) {
      const note = document.createElement('span');
      note.className = 'port-note';
      note.textContent = port.Note;
      portCell.appendChild(note);
    }

    const stateCell = document.createElement('td');
    stateCell.textContent = `${port.Protocols || port.Protocol || ''} · ${port.States}`;

    const processCell = document.createElement('td');
    processCell.className = 'process-cell';
    const processDetails = Array.isArray(port.ProcessDetails) ? port.ProcessDetails : [];
    const applications = [
      ...(Array.isArray(port.Applications) ? port.Applications : []),
      ...processDetails.map((detail) => detail.Application)
    ].filter((value, index, values) => value && values.indexOf(value) === index);
    const applicationLine = document.createElement('span');
    applicationLine.className = 'application-name';
    applicationLine.textContent = applications.map(localizeApplication).join(' / ') || t('unknownApplication');
    processCell.appendChild(applicationLine);
    const processLine = document.createElement('span');
    processLine.className = 'process-meta';
    processLine.textContent = processDetails
      .map((detail) => [
        detail.ProcessName || t('unknownProcess'),
        `PID ${detail.ProcessId}`,
        detail.CompanyName || '',
        detail.IdentityConfidence ? `${t('identityConfidence')} ${localizeIdentityConfidence(detail.IdentityConfidence)}` : ''
      ].filter(Boolean).join(' · '))
      .join('  |  ');
    if (processLine.textContent) {
      processCell.appendChild(processLine);
    }
    processCell.title = [
      applicationLine.textContent,
      processLine.textContent
    ].filter(Boolean).join(' — ');

    const countCell = document.createElement('td');
    countCell.className = 'numeric';
    countCell.textContent = formatNumber(port.Count);

    const newCell = document.createElement('td');
    newCell.className = 'numeric';
    newCell.textContent = formatNumber(port.New60);

    row.append(portCell, stateCell, processCell, countCell, newCell);
    elements.detailRows.appendChild(row);
  });

  window.requestAnimationFrame(() => {
    elements.detailTableWrap.scrollTop = previousScrollTop;
  });
}

function createFactRow(label, value, highlighted = false) {
  const term = document.createElement('dt');
  term.textContent = label;
  const description = document.createElement('dd');
  description.textContent = value || '—';
  if (highlighted) {
    description.classList.add('is-risk');
  }
  return [term, description];
}

function displayAddress(value) {
  if (value === '0.0.0.0') {
    return t('allIpv4');
  }
  if (value === '::') {
    return t('allIpv6');
  }
  if (value === '127.0.0.1') {
    return t('localIpv4');
  }
  if (value === '::1') {
    return t('localIpv6');
  }
  return value || '—';
}

function renderSignalDetail(alert) {
  const isHigh = alert.Severity === 'high';
  const highlightFields = Array.isArray(alert.HighlightFields) ? alert.HighlightFields : [];
  const processDetails = Array.isArray(alert.ProcessDetails) ? alert.ProcessDetails : [];
  const primaryProcess = processDetails[0] || {};
  const application = localizeApplication(alert.Application || primaryProcess.Application);
  const processName = alert.ProcessName || primaryProcess.ProcessName || t('unknownProcess');
  const processId = Number(alert.ProcessId || primaryProcess.ProcessId || 0);
  const identitySource = alert.IdentitySource || primaryProcess.IdentitySource || 'unknown';
  const identityConfidence = alert.IdentityConfidence || primaryProcess.IdentityConfidence || 'none';

  elements.signalDialog.dataset.severity = alert.Severity || 'notice';
  elements.signalSeverity.textContent = isHigh ? t('highRiskObservation') : t('generalObservation');
  elements.signalSeverity.classList.toggle('is-high', isHigh);
  elements.signalTitle.textContent = localizedAlertTitle(alert);
  elements.signalDetail.textContent = [
    localizedAlertDetail(alert),
    timeAgo(alert.Time)
  ].filter(Boolean).join('  ·  ');

  elements.signalRule.replaceChildren();
  const ruleLead = document.createElement('strong');
  ruleLead.textContent = t('riskBasis');
  const ruleText = document.createElement('p');
  ruleText.textContent = localizedAlertRule(alert);
  const riskList = document.createElement('div');
  riskList.className = 'risk-chips';
  localizedRiskFactors(alert).forEach((factor) => {
    const chip = document.createElement('span');
    chip.className = 'risk-chip';
    chip.textContent = factor;
    riskList.appendChild(chip);
  });
  elements.signalRule.append(ruleLead, ruleText, riskList);

  const remoteAddress = alert.RemoteAddress && alert.RemoteAddress !== '0.0.0.0' && alert.RemoteAddress !== '::'
    ? `${alert.RemoteAddress}:${alert.RemotePort || 0}`
    : '';
  const facts = [
    createFactRow(t('application'), application, highlightFields.includes('Application') || application === t('unknownApplication')),
    createFactRow(t('process'), processName, false),
    createFactRow('PID', processId > 0 ? String(processId) : t('cannotDetermine'), processId <= 0),
    createFactRow(t('executablePath'), primaryProcess.ExecutablePath || t('cannotDetermine'), false),
    createFactRow(t('scoreLabel'), t('scoreValue', { score: formatNumber(alert.Score || 0) }), alert.Severity === 'high'),
    createFactRow(t('identitySource'), localizeIdentitySource(identitySource), false),
    createFactRow(t('identityConfidence'), localizeIdentityConfidence(identityConfidence), identityConfidence === 'low' || identityConfidence === 'none'),
    createFactRow(t('protocolState'), [alert.Protocol, alert.State].filter(Boolean).join(' · '), false),
    createFactRow(t('localPort'), String(alert.Port || '—'), highlightFields.includes('Port')),
    createFactRow(t('bindAddress'), displayAddress(alert.LocalAddress), highlightFields.includes('LocalAddress')),
    createFactRow(t('remoteEndpoint'), remoteAddress || t('noFixedRemote'), false),
    createFactRow(t('endpoints'), formatNumber(alert.EndpointCount || 0), false)
  ];
  elements.signalFacts.replaceChildren(...facts.flat());

  const endpoints = Array.isArray(alert.RelatedEndpoints) ? alert.RelatedEndpoints : [];
  elements.signalEndpointCount.textContent = t('relatedEndpointsCount', {
    count: formatNumber(alert.EndpointCount || endpoints.length)
  });
  elements.signalEndpoints.replaceChildren();

  if (endpoints.length === 0) {
    const empty = document.createElement('p');
    empty.className = 'side-placeholder';
    empty.textContent = t('noRelatedEndpoints');
    elements.signalEndpoints.appendChild(empty);
    return;
  }

  endpoints.forEach((endpoint) => {
    const row = document.createElement('div');
    row.className = 'signal-endpoint';
    const suspiciousAddress = endpoint.LocalAddress === '0.0.0.0' || endpoint.LocalAddress === '::';
    const suspiciousApplication = (
      endpoint.Application === '未知应用' ||
      endpoint.IdentityConfidence === 'low' ||
      endpoint.IdentityConfidence === 'none'
    );
    row.classList.toggle('is-risk', suspiciousAddress || suspiciousApplication);

    const route = document.createElement('div');
    route.className = 'signal-endpoint-route';
    const protocol = document.createElement('span');
    protocol.textContent = `${endpoint.Protocol} ${endpoint.State}`;
    const address = document.createElement('strong');
    const remote = endpoint.RemotePort > 0
      ? ` → ${endpoint.RemoteAddress}:${endpoint.RemotePort}`
      : '';
    address.textContent = `${endpoint.LocalAddress}:${endpoint.LocalPort}${remote}`;
    route.append(protocol, address);

    const owner = document.createElement('div');
    owner.className = 'signal-endpoint-owner';
    owner.textContent = [
      localizeApplication(endpoint.Application),
      endpoint.ProcessName || t('unknownProcess'),
      `PID ${endpoint.ProcessId}`,
      endpoint.CompanyName || '',
      localizeIdentityConfidence(endpoint.IdentityConfidence || 'none')
    ].join(' · ');
    row.append(route, owner);
    elements.signalEndpoints.appendChild(row);
  });
}

function openSignal(alert) {
  selectedSignalId = alert.Id;
  renderSignalDetail(alert);
  if (!elements.signalDialog.open) {
    elements.signalDialog.showModal();
  }
}

function renderExposureDialog(category) {
  const definitions = {
    system: {
      label: t('exposureSystem'),
      note: `这些监听通常由 ${snapshot?.summary?.platformName || '当前系统'} 的系统组件提供。可结合端口、进程和当前使用场景确认是否符合预期。`
    },
    application: {
      label: t('exposureApplication'),
      note: '这些监听由已识别的软件创建，通常属于正常功能。可结合你正在运行的程序判断。'
    },
    unknown: {
      label: t('exposureUnknown'),
      note: '这些端口无法可靠关联到具体应用，建议优先核对进程名、PID 和所属端口区段。'
    }
  };
  const definition = definitions[category] || definitions.system;
  const categoryCountKeys = {
    system: 'exposureSystemCount',
    application: 'exposureApplicationCount',
    unknown: 'exposureUnknownCount'
  };
  const exposures = (snapshot?.exposures || [])
    .filter((exposure) => exposure.Category === category)
    .sort((left, right) => Number(left.Port) - Number(right.Port));

  elements.exposureDialog.dataset.category = category;
  elements.exposureDialogKind.textContent = definition.label;
  elements.exposureDialogTitle.textContent = '外部监听明细';
  const totalCount = snapshot?.summary?.[categoryCountKeys[category]] || exposures.length;
  elements.exposureDialogSummary.textContent = `共 ${formatNumber(totalCount)} 个端口，面向其他设备可连接`;
  elements.exposureDialogNote.textContent = definition.note;
  elements.exposureDialogList.replaceChildren();

  if (exposures.length === 0) {
    const empty = document.createElement('p');
    empty.className = 'side-placeholder';
    empty.textContent = '当前没有这一类外部监听。';
    elements.exposureDialogList.appendChild(empty);
    return;
  }

  exposures.forEach((exposure) => {
    const row = document.createElement('button');
    row.type = 'button';
    row.className = 'exposure-detail-row';
    row.classList.toggle('is-unknown', category === 'unknown');

    const port = document.createElement('span');
    port.className = 'exposure-detail-port';
    port.textContent = `${exposure.Protocol} ${exposure.Port}`;

    const owner = document.createElement('span');
    owner.className = 'exposure-detail-owner';
    const application = document.createElement('strong');
    application.textContent = localizeApplication(exposure.Application);
    const process = document.createElement('span');
    process.textContent = `${exposure.Process || '未知进程'} · PID ${exposure.ProcessId}`;
    owner.append(application, process);

    const note = document.createElement('span');
    note.className = 'exposure-detail-note';
    note.textContent = exposure.Note || exposure.Address;

    const action = document.createElement('span');
    action.className = 'exposure-detail-action';
    action.textContent = '查看区段 ›';

    row.append(port, owner, note, action);
    row.addEventListener('click', () => {
      elements.exposureDialog.close();
      openBucket(Number(exposure.BucketId));
    });
    elements.exposureDialogList.appendChild(row);
  });
}

function openExposureDialog(category) {
  selectedExposureCategory = category;
  renderExposureDialog(category);
  if (!elements.exposureDialog.open) {
    elements.exposureDialog.showModal();
  }
}

function renderSnapshot() {
  renderSummary();
  renderBuckets();
  renderSignals();
  renderExposures();
  renderDetail();
  if (selectedBucketId !== null && elements.detailDialog.open) {
    refreshSelectedBucketDetail();
  }
  if (snapshot && selectedExposureCategory) {
    renderExposureDialog(selectedExposureCategory);
  }
  if (snapshot && selectedSignalId) {
    const updatedAlert = (snapshot.alerts || []).find((alert) => alert.Id === selectedSignalId);
    if (updatedAlert) {
      renderSignalDetail(updatedAlert);
    }
    else {
      elements.signalDialog.close();
    }
  }
}

async function refreshSelectedBucketDetail() {
  if (selectedBucketId === null || !snapshot) {
    return;
  }
  const bucketId = Number(selectedBucketId);
  bucketDetailController?.abort();
  const controller = new AbortController();
  bucketDetailController = controller;
  try {
    const response = await fetch(`/api/bucket?id=${bucketId}`, {
      method: 'POST',
      cache: 'no-store',
      signal: controller.signal
    });
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }
    const result = await response.json();
    if (!result.ok) {
      throw new Error(result.error || 'Bucket detail request failed');
    }
    if (Number(selectedBucketId) !== bucketId) {
      return;
    }
    selectedBucketDetail = result;
    renderDetail();
  }
  catch (error) {
    if (error.name === 'AbortError') {
      return;
    }
    console.error(error);
    if (Number(selectedBucketId) === bucketId) {
      elements.detailHint.textContent = t('portDetailLoadFailed');
    }
  }
  finally {
    if (bucketDetailController === controller) {
      bucketDetailController = null;
    }
  }
}

function openBucket(bucketId) {
  selectedBucketId = Number(bucketId);
  selectedBucketDetail = null;
  renderDetail();
  if (!elements.detailDialog.open) {
    elements.detailDialog.showModal();
  }
  refreshSelectedBucketDetail();
}

function scheduleNextPoll(delay = POLL_INTERVAL_MS) {
  window.clearTimeout(timerId);
  timerId = null;
  if (monitorState === 'active' && document.visibilityState === 'visible') {
    timerId = window.setTimeout(pollSnapshot, delay);
  }
}

function requestSessionReset() {
  if (sessionResetPromise) {
    return sessionResetPromise;
  }

  const resetPromise = fetch('/api/new-session', {
    method: 'POST',
    cache: 'no-store'
  })
    .then((response) => {
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`);
      }
      return response.json();
    })
    .then((result) => {
      if (!result.ok) {
        throw new Error(result.error || 'Session reset failed');
      }
      sessionResetRequired = false;
    })
    .finally(() => {
      if (sessionResetPromise === resetPromise) {
        sessionResetPromise = null;
      }
    });

  sessionResetPromise = resetPromise;
  return resetPromise;
}

function requestHistoryReset() {
  if (historyResetPromise) {
    return historyResetPromise;
  }

  const resetPromise = fetch('/api/history?reset=true', {
    method: 'POST',
    cache: 'no-store'
  })
    .then((response) => {
      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`);
      }
      return response.json();
    })
    .then((result) => {
      if (!result.ok) {
        throw new Error(result.error || 'History reset failed');
      }
      historyResetRequired = false;
      historyEnabled = Boolean(result.enabled);
    })
    .finally(() => {
      if (historyResetPromise === resetPromise) {
        historyResetPromise = null;
      }
    });

  historyResetPromise = resetPromise;
  return resetPromise;
}

async function pollSnapshot() {
  if (monitorState !== 'active' || requestInFlight) {
    return;
  }

  requestInFlight = true;
  if (!snapshot) {
    setLiveState('loading', 'establishing');
  }
  currentRequestController = new AbortController();

  try {
    const response = await fetch('/api/snapshot', {
      method: 'POST',
      cache: 'no-store',
      signal: currentRequestController.signal
    });
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }
    const nextSnapshot = await response.json();
    if (!nextSnapshot.ok) {
      throw new Error(nextSnapshot.error || 'Invalid response');
    }
    snapshot = nextSnapshot;
    renderSnapshot();
    setLiveState('live', 'live');
  }
  catch (error) {
    if (error.name === 'AbortError') {
      return;
    }
    console.error(error);
    setLiveState('error', 'disconnected');
    elements.heroMeta.textContent = t('loadFailure');
  }
  finally {
    requestInFlight = false;
    currentRequestController = null;
    scheduleNextPoll();
  }
}

function clearObservationView() {
  snapshot = null;
  selectedBucketId = null;
  selectedBucketDetail = null;
  bucketDetailController?.abort();
  bucketDetailController = null;
  selectedSignalId = null;
  selectedExposureCategory = null;
  if (elements.detailDialog.open) {
    elements.detailDialog.close();
  }
  if (elements.signalDialog.open) {
    elements.signalDialog.close();
  }
  if (elements.exposureDialog.open) {
    elements.exposureDialog.close();
  }

  elements.endpointCount.textContent = '—';
  elements.listeningPortsCount.textContent = '—';
  elements.occupiedPorts.textContent = '—';
  elements.establishedCount.textContent = '—';
  elements.newRate.textContent = '—';
  elements.signalCount.textContent = '0';
  elements.exposureCount.textContent = '—';
  elements.exposureSummary.replaceChildren();
  elements.exposureFocus.replaceChildren();
  elements.heroMeta.textContent = t('stoppedEmptyHint');

  cardElements.forEach((card) => {
    card.classList.add('is-loading');
    card.classList.remove('is-idle');
    card.dataset.severity = 'normal';
    card.style.setProperty('--load', '0');
    card.style.setProperty('--coverage', '0');
    card.querySelector('.occupied-value').textContent = '—';
    card.querySelector('.coverage span').textContent = '0%';
    card.querySelectorAll('.state-chip').forEach((chip) => {
      chip.hidden = true;
    });
    card.querySelector('.sector-foot strong').textContent = '—';
    card.querySelector('.sector-foot .rate').textContent = `— ${t('rateUnit')}`;
    card.querySelectorAll('.spark-bar').forEach((bar) => {
      bar.style.setProperty('--spark', '0');
    });
  });

  elements.signalList.replaceChildren();
  const empty = document.createElement('div');
  empty.className = 'empty-state';
  const orbit = document.createElement('span');
  orbit.className = 'empty-orbit';
  orbit.setAttribute('aria-hidden', 'true');
  const title = document.createElement('strong');
  const hint = document.createElement('span');
  empty.append(orbit, title, hint);
  elements.signalList.appendChild(empty);
  applyEmptySignalState(empty);

  if (currentHistorySummary) {
    currentHistorySummary = {
      ...currentHistorySummary,
      historyApplicationCount: 0,
      historyPortCount: 0
    };
    applyHistoryState(currentHistorySummary);
  }
}

async function setMonitorState(nextState) {
  if (!['active', 'paused', 'stopped'].includes(nextState)) {
    return;
  }
  if (nextState === monitorState) {
    const shouldRetrySessionReset = (
      nextState === 'active' &&
      currentLiveMode === 'error' &&
      (sessionResetRequired || historyResetRequired)
    );
    if (!shouldRetrySessionReset) {
      return;
    }
  }
  monitorState = nextState;
  window.clearTimeout(timerId);
  currentRequestController?.abort();

  const stateIndex = {
    active: 0,
    paused: 1,
    stopped: 2
  };
  elements.monitorSwitch.dataset.state = nextState;
  elements.monitorSwitch.style.setProperty('--monitor-index', stateIndex[nextState]);
  elements.monitorSwitch.querySelectorAll('[data-monitor-state]').forEach((button) => {
    const selected = button.dataset.monitorState === nextState;
    button.classList.toggle('is-active', selected);
    button.setAttribute('aria-pressed', String(selected));
  });
  const emptySignalState = elements.signalList.querySelector('.empty-state');
  if (emptySignalState) {
    applyEmptySignalState(emptySignalState);
  }

  if (nextState === 'active') {
    if (sessionResetRequired || historyResetRequired) {
      try {
        const resets = [];
        if (sessionResetRequired) {
          resets.push(requestSessionReset());
        }
        if (historyResetRequired) {
          resets.push(requestHistoryReset());
        }
        await Promise.all(resets);
      }
      catch (error) {
        console.error(error);
        setLiveState('error', 'disconnected');
        elements.heroMeta.textContent = t('loadFailure');
        return;
      }
      if (monitorState !== 'active') {
        return;
      }
    }
    if (snapshot) {
      setLiveState('live', 'live');
    }
    scheduleNextPoll(0);
  }
  else if (nextState === 'paused') {
    setLiveState('paused', 'paused');
  }
  else {
    setLiveState('stopped', 'stopped');
    sessionResetRequired = true;
    historyResetRequired = true;
    clearObservationView();
    requestSessionReset().catch((error) => {
      console.error(error);
    });
    requestHistoryReset().catch((error) => {
      console.error(error);
    });
  }
}

elements.monitorSwitch.querySelectorAll('[data-monitor-state]').forEach((button) => {
  button.addEventListener('click', () => {
    setMonitorState(button.dataset.monitorState);
  });
});

elements.thresholdSwitch.querySelectorAll('[data-threshold]').forEach((button) => {
  button.addEventListener('click', () => {
    setObservationThreshold(button.dataset.threshold);
  });
});

elements.historyReveal.addEventListener('click', () => {
  revealHistoryFolder();
});

elements.detailClose.addEventListener('click', () => {
  elements.detailDialog.close();
});

elements.detailDialog.addEventListener('click', (event) => {
  if (event.target === elements.detailDialog) {
    elements.detailDialog.close();
  }
});

elements.detailDialog.addEventListener('close', () => {
  selectedBucketId = null;
  selectedBucketDetail = null;
  bucketDetailController?.abort();
  bucketDetailController = null;
});

elements.signalClose.addEventListener('click', () => {
  elements.signalDialog.close();
});

elements.signalDialog.addEventListener('click', (event) => {
  if (event.target === elements.signalDialog) {
    elements.signalDialog.close();
  }
});

elements.signalDialog.addEventListener('close', () => {
  selectedSignalId = null;
});

elements.exposureDialogClose.addEventListener('click', () => {
  elements.exposureDialog.close();
});

elements.exposureDialog.addEventListener('click', (event) => {
  if (event.target === elements.exposureDialog) {
    elements.exposureDialog.close();
  }
});

elements.exposureDialog.addEventListener('close', () => {
  selectedExposureCategory = null;
});

elements.signalBucketButton.addEventListener('click', () => {
  const alert = snapshot?.alerts?.find((item) => item.Id === selectedSignalId);
  const bucketId = alert?.BucketId;
  elements.signalDialog.close();
  if (bucketId) {
    openBucket(Number(bucketId));
  }
});

document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'hidden') {
    window.clearTimeout(timerId);
    timerId = null;
    currentRequestController?.abort();
  }
  else if (monitorState === 'active') {
    scheduleNextPoll(0);
  }
});

applyTheme();
applyStaticLanguage();
applyThresholdState('balanced');
initializeCards();
scheduleNextPoll(0);
