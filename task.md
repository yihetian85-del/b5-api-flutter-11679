# B5 接口联调 · Flutter 移动端 · 困难 · #11679

- **任务/包编号**：`B5-API-FLUTTER-11679`
- **来源题号**：ClawHunt problem `20692`，`#11679`
- **技术栈**：Flutter 3.50.4 / Dart 3.14.4；移动端（Android/iOS 工程），本地纯 Dart HTTP API
- **难度**：困难
- **初始 workspace**：`app/`（可运行 Flutter 代码）、`mock_api/`（纯 Dart 本地 API）
- **隐藏验收**：`verifier/`（评测方使用，对解题者隐藏；使用独立数据和故障注入）
- **路线**：接口联调。围绕分页、不可见请求结果、多步占座/出票、幂等、重试退避、持久化恢复与乐观并发冲突

## 1. 场景

“青岚渡口”是渡口船票柜台 App。工作人员查看班次、选择舱位和人数、占座并出票，再在“船票”列表中查看或退票。出票不是单次请求：它先向服务端申请占座，再确认支付令牌，成功后才生成船票；失败或 App 被杀时必须避免重复出票和遗留占座。

本任务使用合成场景：班次、船名、航线、票号、时间、支付令牌和联调 Key 均为虚构；不含真实客户、生产数据、品牌、账号、支付渠道或凭据。App 只连接本机 `mock_api`，不调用外部网络或付费服务。

## 2. 用户轨迹（四轮）

### 第一轮：列表只看到第一页，翻页和刷新还会互相覆盖

现场负责人反馈：

> 班次列表永远只有前几条，点“加载更多”后前面的班次消失；我先点了加载更多，又点刷新，较慢的旧请求回来把新列表盖掉了。先把班次列表、详情和基础错误状态接通：游标分页必须合并并去重，刷新时旧请求结果必须丢弃。加载中、空列表、失败重试都要有明确状态。

同时工程负责人补充：

> 本地联调 API 在 `mock_api/`，默认 `http://127.0.0.1:8788`，合成 Key 是 `X-Api-Key: b5-ferry-demo-11679`。列表每页 5 条，`nextCursor` 是服务端不透明游标，按原样传回，不要自己解析或拼接。环境没有真机/模拟器，验收先用 `flutter test` 和本地 API。

目标：

- `GET /api/v1/sailings?limit=5&cursor=...`；第一页没有 `cursor`；
- 分页结果按 `id` 合并、去重并保留已加载页；`nextCursor` 为 `null` 时不再显示加载更多；
- 展开详情时显示班次、舱位、余票、票价和班次版本；
- 刷新/重进时较旧请求不得覆盖较新请求；错误要可重试，不无限自动重试 GET；
- 保留加载、空列表、错误/重试等 UI 状态。

### 第二轮：预订会重复占座、重复出票，失败也不释放占座

票务主管反馈：

> 点“预订并出票”偶尔会出现两次占座，甚至两张票；确认接口超时或 503 后重试，服务端已经出票，客户端却又从头占座。确认失败时还留着占座。服务端要求所有写请求都有幂等键，占座还要带班次版本。现在接口联调没有把这些信息传对，失败也没有补偿。需要把它做成一个可恢复的多步预订流程。

目标：

- 预订必须按“占座 → 确认出票”顺序，分别为 hold 和 confirm 使用不同的 `Idempotency-Key`；
- 占座请求带 `expectedVersion`（来自当前详情）、`seatClass`、`seats`；人数限制 1–4，未选到可售舱位时不能发请求；
- 占座成功但确认失败时，必须尽力释放占座（`DELETE /api/v1/holds/{id}`，带幂等键）；确认收到 410 `hold_expired` 时清掉待恢复记录，不继续确认；
- 瞬态故障（网络异常、超时、502/503/504、429）对每个逻辑写操作最多尝试 3 次；重试复用原幂等键和原请求体；
- 429 必须尊重 `Retry-After`；其他瞬时失败使用递增退避；4xx 不自动重试；
- 确认成功但响应丢失时，用原幂等键重放不能生成第二张票；
- 占座返回 409 `sailing_changed` / `inventory_conflict` 时不能盲目重试；应以服务端返回的 `error.details.current` 刷新班次并显示余票/版本变化；
- 服务端返回 422 或 401 时必须显示可理解错误，不循环重试，也不假装成功；
- 重试耗尽时不能吞掉错误或假装成功，必须抛出可识别的待恢复异常并保留本地记录（见下一轮）。

### 第三轮：App 被杀后，已经占住的座位怎么办

运维值班反馈：

> 出票确认时 App 被系统杀掉，重启后只看到列表，待确认的预订丢了；还有用户重复点击后留下多个占座。重试耗尽或进程重启后要能恢复同一笔预订：恢复占座时不能新建新占座，恢复确认时不能重复出票。超过占座有效期（服务端返回 410）就明确告诉用户占座已过期，不要无限恢复。

目标：

- 引入持久化 `PendingReservation` 日志（本机文件或可注入的 `BookingJournal`），保存：
  -  sailingId、seatClass、seats、expectedVersion；
  -  hold / confirm / release 三个独立的幂等键；
  -  paymentToken、创建时间，以及已获得的 `holdId`；
- 发起占座前先持久化；拿到 holdId 后更新；确认成功后清除；
- 确认重试耗尽时保留记录，抛出 `BookingOperationPendingException`；App 启动时自动、或用户手动点“恢复”时用**原 holdId、原 confirm 幂等键、原 paymentToken**继续确认；
- 没有 holdId 时用原 hold 幂等键和原请求体重试占座，拿到同一个 hold 后继续确认；不能绕过服务端重新生成新操作；
- 确认明确失败时清除记录（需要的情况下先释放占座）；410 已过期时清除并显示过期；
- App 重启后能看到恢复出的船票；待恢复状态有可见入口；
- `FileBookingJournal` 写入必须是可恢复的，不在中断时留下损坏 JSON；测试可用 `MemoryBookingJournal` 注入。

### 第四轮：退票冲突和最后的回归

客服主管反馈：

> 退票时另一个终端刚刚改过这张票，服务端会返回 409。现在“退票”会直接显示一个含糊错误，有时还反复点。需要显示服务端版本并让工作人员明确使用服务端版本；不能自动覆盖，也不能继续用旧 `If-Match` 重试。退票成功、失败、401、422 和 App 原有列表/详情/预订功能都要回归。

目标：

- `POST /api/v1/bookings/{id}/cancel` 必须带 `If-Match: "<version>"` 和 `Idempotency-Key`；
- 409 `version_conflict` / `already_cancelled` 必须抛出 `BookingVersionConflictException`（含 `current` 船票），界面展示 `cancel-conflict`、`服务端版本 N`，并提供“使用服务端版本”操作；不自动重试；
- 退票成功更新本地卡片为“已退票”、版本加 1；瞬态失败按同一个取消幂等键重试；
- 401 只显示一次错误，不重试；422 显示错误，不循环重试；
- 保留已有班次列表/详情、船票列表、分页、预订、待恢复、加载/空/错误状态；隐藏验收会用独立班次、船票、票号和故障计划，不依赖样例 ID。

## 3. API 合同（v1）

本地 mock API 默认地址 `http://127.0.0.1:8788`。所有 `/api/v1` 请求必须带：

```http
X-Api-Key: b5-ferry-demo-11679
Accept: application/json
```

该 Key 是合成联调标识，不是真实凭证。写请求还要带 `Content-Type: application/json`。

### 3.1 班次分页与详情

```http
GET /api/v1/sailings?limit=5&cursor=<opaque>
GET /api/v1/sailings/{id}
```

分页响应 200：

```json
{
  "items": [
    {
      "id": "SAIL-11679-001",
      "route": "青岚渡口 → 云栖屿",
      "vessel": "青岚1号",
      "departsAt": "2026-12-28T08:00:00.000Z",
      "status": "scheduled",
      "version": 1,
      "lowestFareCents": 3800,
      "seatsAvailable": 24,
      "seatClasses": [
        {"code": "standard", "label": "普通舱", "fareCents": 3800, "seatsAvailable": 18},
        {"code": "upper", "label": "上层观景舱", "fareCents": 5600, "seatsAvailable": 6}
      ]
    }
  ],
  "nextCursor": "offset:5",
  "total": 8
}
```

详情响应 200：`{"sailing": { ...同上... }}`。`nextCursor` 为 `null` 表示没有下一页；`total` 是当前条件下的总班次数。服务端按 `departsAt` 升序、`id` 升序稳定排序。

### 3.2 船票分页

```http
GET /api/v1/bookings?limit=5&cursor=<opaque>
```

响应 200：

```json
{
  "items": [
    {
      "id": "BKG-11679-001",
      "sailingId": "SAIL-11679-001",
      "route": "青岚渡口 → 云栖屿",
      "vessel": "青岚1号",
      "departsAt": "2026-12-28T08:00:00.000Z",
      "seatClass": "standard",
      "seatClassLabel": "普通舱",
      "seats": 1,
      "totalCents": 3800,
      "status": "confirmed",
      "version": 1,
      "ticketCode": "QL-11679-1",
      "createdAt": "2026-12-27T08:00:00.000Z",
      "cancelledAt": null
    }
  ],
  "nextCursor": null,
  "total": 3
}
```

`status` 为 `confirmed` 或 `cancelled`；列表不得依赖样例 ID 或条数。

### 3.3 占座

```http
POST /api/v1/sailings/{id}/holds
Idempotency-Key: <opaque-logical-operation-id>
```

```json
{"seatClass": "standard", "seats": 2, "expectedVersion": 1}
```

- 成功 201：`{"hold": {"id": "HOLD-...", "sailingId": "...", "seatClass": "standard", "seatClassLabel": "普通舱", "seats": 2, "totalCents": 7600, "expiresAt": "..."}}`；
- 班次版本过期/变化：409 `sailing_changed`，`error.details.current` 是完整班次；
- 余票不足：409 `inventory_conflict`，`error.details.current` 是完整班次；
- 相同幂等键、相同方法/路径/规范化 body 重放返回第一次成功响应，不重复创建占座；
- 占座有服务端过期时间；过期占座不能确认。

### 3.4 确认出票

```http
POST /api/v1/holds/{holdId}/confirm
Idempotency-Key: <opaque-logical-operation-id>
```

```json
{"paymentToken": "demo-pay-..."}
```

- 成功 201/200：`{"booking": { ...3.2 的船票对象... }}`；
- 占座过期/不存在：410 `hold_expired`；
- 422：`validation_error`；
- 相同幂等键重放返回第一次成功响应；服务端可能已经提交成功但响应丢失，重试不得生成第二张票；
- 新的确认幂等键不得重复确认同一已占用 hold。

### 3.5 释放占座

```http
DELETE /api/v1/holds/{holdId}
Idempotency-Key: <opaque-logical-operation-id>
```

成功/幂等重放：204。释放已过期或不存在的 hold 也按成功幂等处理。确认已明确失败时应尽力调用；重试耗尽或结果不确定时不要因为释放失败而吞掉原错误。

### 3.6 退票

```http
POST /api/v1/bookings/{id}/cancel
If-Match: "<version>"
Idempotency-Key: <opaque-logical-operation-id>
```

- 成功 200：`{"booking": {...status: "cancelled", version: 原版本+1...}}`；
- 版本不匹配：409 `version_conflict`，`error.details.current` 是完整船票；
- 已退票：409 `already_cancelled`，`error.details.current` 是完整船票；
- 相同幂等键重放返回第一次成功响应；不同的新幂等键不得重复修改版本；
- 缺少 `If-Match` 或格式错误：428 `precondition_required`。

### 3.7 错误 envelope、重试与幂等

```json
{
  "error": {
    "code": "version_conflict",
    "message": "船票版本冲突",
    "details": {"current": {"...": "完整对象"}}
  }
}
```

| HTTP | code | 含义 |
|---|---|---|
| 401 | `unauthorized` | 缺少/错误的 `X-Api-Key` |
| 404 | `sailing_not_found` / `booking_not_found` | 资源不存在 |
| 409 | `sailing_changed` / `inventory_conflict` | 班次版本或余票变化 |
| 409 | `version_conflict` / `already_cancelled` | 退票；`details.current` 是当前船票 |
| 410 | `hold_expired` | 占座过期/已释放/不存在 |
| 422 | `validation_error` | 参数校验失败 |
| 428 | `precondition_required` / `idempotency_key_required` | 缺少写请求条件头 |
| 429 | `rate_limited` | 限流；响应头 `Retry-After: <seconds>` |
| 502/503/504 | `service_unavailable` 等 | 瞬态服务错误 |

- 瞬态故障：`FerryTransportException`（网络/超时）、HTTP 429/502/503/504，以及客户端标记为瞬态的 5xx；对每个逻辑写操作最多 3 次尝试；
- 重试必须复用同一个 `Idempotency-Key` 和同一个 body；429 优先按 `Retry-After`，其余使用递增退避；
- 任何 4xx 不自动重试；429 是限流重试的例外，但仍计入 3 次上限；
- 逻辑写操作包括：hold、confirm、release、cancel；`release` 是补偿，尽力而为但同样要带幂等键；
- 退票成功后列表/卡片状态和版本要更新；确认已退票后再次退票的新逻辑操作显示冲突而不是重复成功。

## 4. 必须保留的公共接口与注入点

评测方不读取参考实现内部文件；它通过公开库和公开 widget key 驱动 App。App 包名为 `qinglan_ferry`。

### 4.1 App 入口

```dart
QinglanFerryApp({
  Key? key,
  FerryApi? api,
  String apiBaseUrl = 'http://127.0.0.1:8788',
  String apiKey = 'b5-ferry-demo-11679',
  BookingJournal? journal,
  RetryPolicy retryPolicy = const RetryPolicy(),
  Future<void> Function(Duration)? sleep,
  Directory? storeDirectory,
})
```

- `api` 可注入独立 `FerryApi`；未提供时用 `apiBaseUrl` / `apiKey` 创建 HTTP 客户端；
- `journal` 可注入 `MemoryBookingJournal` / `FileBookingJournal`；未提供时使用持久化文件日志；
- `retryPolicy` 和 `sleep` 可注入，以便测试 429/退避而不用真的等待；
- 评测方会在 `HttpFerryApi(transport: <independent FerryTransport>)` 上注入独立合成数据和故障，**不会**使用 `mock_api` 的样例 ID。

### 4.2 公开 API 客户端与传输层

`lib/ferry_app.dart` 必须导出：

```dart
abstract class FerryTransport {
  Future<FerryResponse> send(FerryRequest request);
}

class HttpFerryApi implements FerryApi {
  HttpFerryApi({required FerryTransport transport, String apiKey = '...'});
  // 方法见下
}

abstract class FerryApi {
  Future<SailingPage> fetchSailings({String? cursor, int limit = 5});
  Future<Sailing> fetchSailing(String sailingId);
  Future<BookingPage> fetchBookings({String? cursor, int limit = 5});
  Future<Hold> createHold({
    required String sailingId,
    required String seatClass,
    required int seats,
    required int expectedVersion,
    required String idempotencyKey,
  });
  Future<Booking> confirmHold({
    required String holdId,
    required String paymentToken,
    required String idempotencyKey,
  });
  Future<void> releaseHold({required String holdId, required String idempotencyKey});
  Future<Booking> cancelBooking({
    required String bookingId,
    required int expectedVersion,
    required String idempotencyKey,
  });
}
```

`FerryTransport` 是公开传输注入点；`HttpFerryApi` 必须负责路径、查询、API Key、`Idempotency-Key`、`If-Match`、JSON body 和 429 `Retry-After` 的 HTTP 语义，不能绕过注入的 transport 请求样例服务器。

`BookingCoordinator` 必须保留以下公开行为（评测方会直接用注入的 `FerryApi` 和 `MemoryBookingJournal` 验证）：

```dart
BookingCoordinator({
  required FerryApi api,
  required BookingJournal journal,
  RetryPolicy retryPolicy = const RetryPolicy(),
  Future<void> Function(Duration)? sleep,
  String Function()? idGenerator,
})

Future<Booking> reserve({required Sailing sailing, required String seatClass, required int seats});
Future<Booking?> resumePending();
Future<Booking> cancel({required Booking booking, String? idempotencyKey});
```

公开异常类型：

- `BookingOperationPendingException`：确认或重试耗尽的待恢复状态；
- `SailingChangedException`：班次版本/余票冲突，带 `current`；
- `HoldExpiredException`：410 占座过期；
- `BookingVersionConflictException`：退票 409，带 `current`；
- `FerryApiException`：HTTP/网络错误映射，含 `statusCode`、`code`、`message`、`details` 和可空 `retryAfter`。

### 4.3 日志与重试策略

`BookingJournal` 接口（可注入）：

```dart
Future<PendingReservation?> readPending();
Future<void> writePending(PendingReservation reservation);
Future<void> clearPending();
```

`PendingReservation` 至少保存：`operationId`、`sailingId`、`seatClass`、`seats`、`expectedVersion`、三个独立幂等键、`paymentToken`、`createdAt` 和可空 `holdId`。`FileBookingJournal` 写入应可恢复（临时文件 + 原子替换）。

`RetryPolicy` 至少支持 `maxAttempts`（默认 3）、`baseDelay`、`maxDelay`；评测会注入零等待或记录 sleep 的实现。

### 4.4 App 公开 widget key 与显示文案

班次页：

- `tab-sailings`、`tab-bookings`；
- `sailings-loading`、`sailings-error`、`sailings-retry`、`sailings-empty`、`sailings-list`、`sailings-count`、`sailings-refresh`、`sailings-load-more`；
- `sailing-card-<id>`；
- `sailings-count` 显示 `共 N 班`。

详情/出票：

- `sailing-detail`、`sailing-detail-close`；
- `class-option-standard`、`class-option-upper`；
- `seats-minus`、`seats-plus`、`selected-seats`（显示 `N 张`）、`booking-total`（显示 `合计 ¥xx.xx`）；
- `reserve-button`、`booking-progress`、`booking-progress-stage`、`booking-error`、`booking-retry`、`booking-success`、`booking-success-code`；
- `sailing-changed`。

船票/待恢复/冲突：

- `bookings-loading`、`bookings-error`、`bookings-retry`、`bookings-empty`、`bookings-list`、`bookings-count`、`bookings-refresh`、`bookings-load-more`；
- `booking-card-<id>`、`booking-status-<id>`（显示 `已出票` / `已退票`）、`cancel-booking-<id>`；
- `pending-banner`、`pending-message`、`pending-retry`；
- `cancel-conflict`、`cancel-conflict-version`（显示 `服务端版本 N`）、`cancel-conflict-refresh`、`cancel-error`；
- `bookings-count` 显示 `共 N 张`。

具体视觉样式可以调整，但 key、可见文案语义和条数/版本含义必须保留。等待中的 spinner 不能永久卡住，错误状态必须可恢复。

## 5. 初始 workspace 与运行

```text
app/
  lib/
    ferry_app.dart
    src/api/          # FerryApi、HttpFerryApi、FerryTransport
    src/booking/      # Coordinator、Journal、RetryPolicy
    src/models/
    src/ui/
  test/
    ferry_flow_test.dart
    support/visible_ferry_transport.dart
  android/ ios/
  pubspec.yaml  pubspec.lock
mock_api/
  bin/server.dart
  lib/ferry_mock_api.dart
  tool/self_check.dart
  pubspec.yaml  pubspec.lock
```

启动本地 API：

```bash
cd mock_api
dart pub get
dart run bin/server.dart --host 127.0.0.1 --port 8788
```

纯 Dart 自检：

```bash
dart run tool/self_check.dart
```

运行 App 测试：

```bash
cd app
flutter pub get
flutter test
```

- 初始可见测试：**13 个，4 个通过、9 个失败**；
- 通过的 4 个是基础列表/详情与 happy path 相关行为；
- 失败的是分页合并、旧响应丢弃、写请求条件头、重试/退避、确认响应丢失、补偿、持久化恢复和取消条件头；
- 初始 `HttpFerryApi` 会省略写请求的 `Idempotency-Key`/`If-Match`，初始 `BookingCoordinator` 没有持久化日志、重试、补偿或冲突翻译，初始班次 UI 用新页覆盖旧页且没有过期请求保护；这是预期故障。
- 初始 mock API 是完整的，不接受缺少 `Idempotency-Key` 的写请求；初始 App 的写操作因此会被 428 拒绝，这正需要修复。  
- 任务不要求 Web 或桌面构建；项目是 Android/iOS 移动端工程。验收用 Dart VM 的 `flutter test` 和本地 HTTP。不要新增第三方包。

App 可以用本地 API 运行：

```bash
cd app
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8788
```

Android 模拟器将 `127.0.0.1` 换成 `10.0.2.2`；iOS 模拟器可直接用 `127.0.0.1`。不要求启动真机/模拟器。

## 6. 验收标准

1. **环境可独立复现**：Flutter 3.50.4 / Dart 3.14.4 下 `flutter pub get` 成功；`flutter test` 可在评测方注入隐藏 suite 后执行；不依赖 Android Emulator、真实后端、外部付费服务或真实凭据。
2. **分页与状态**：班次/船票游标分页合并、去重、计数正确；刷新/旧请求不覆盖新结果；加载、空、错误、重试状态正确。
3. **API 合同**：路径/查询/body、API Key、`Idempotency-Key`、`If-Match`、`Retry-After` 和错误 envelope 映射正确；`HttpFerryApi` 走注入的 `FerryTransport`。
4. **预订 saga**：按 hold→confirm 顺序，幂等键独立；确认响应丢失不重复出票；确认明确失败释放占座；410/409/422/401 按合同处理；重试上限 3 次且复用幂等键，429 尊重 `Retry-After`。
5. **持久化恢复**：hold/confirm 前持久化、恢复时不新建 hold 或重复出票；重试耗尽保留 `PendingReservation`；App 启动可恢复；410 清除；内存与文件 journal 可注入测试。
6. **退票冲突**：使用 `If-Match` 和幂等键；409 显示服务端版本并提供使用服务端版本；不自动重试；成功更新 UI 和版本。
7. **隐藏独立数据**：隐藏 suite 使用不同班次/船票 ID、版本、票号、故障注入和传输层实现；硬编码 `mock_api` 样例数据不能通过。
8. **多正确实现**：`solutions/reference` 与 `solutions/alt` 都必须通过；`negative/incomplete` 和 `negative/hardcoded` 必须不通过。
9. **来源与授权**：代码/数据/文档注明来源；MIT 许可及 AI 模型训练/评测/改写许可；无真实生产数据、有效凭证、个人隐私或真实品牌。

## 7. 范围与边界

**包含**：班次/船票列表与详情、游标分页、多步预订、占座/确认/释放、幂等、退避、429、持久化恢复、退票乐观并发、错误与冲突 UI、公开注入点、独立 verifier。

**不包含**：真实支付、真实出票、账号体系、推送、后台任务、地图、照片、数据库、真实网络部署、Web/桌面构建、Android/iOS 真机或应用商店打包。平台网络监听不在范围内；网络状态通过请求失败/成功和 App 启动恢复体现。

## 8. 来源与许可

本任务的应用、API、样例数据、测试和文档均为原创合成内容；没有复用“巡检回传/栖页借阅/桌游角/南岸夜集”。完整来源、授权、AI 训练/评测/改写许可（MIT + explicit AI permission）、独立验证、负例和校验和见 `provenance.md`、`uniqueness.md`、`LICENSE`、`verification-log.md` 和 `checksums.txt`。
