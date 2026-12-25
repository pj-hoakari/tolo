# TOLO
Traffic Observation & Live Operations

このリポジトリは、TOLO の全サービスを実物の RPC でつないで確かめる結合環境である  
各サービスの実装リポジトリにある compose は、そのサービス単体を RPC のモックで確かめるためのものである  
サービス同士が実際に連携できるかは、このリポジトリの compose で確かめる  
どの compose も開発と検証のためのもので、本番では使わない

## 前提

- Docker（Compose v2）
- [Task](https://taskfile.dev)
- `curl`・`jq`（トークンの発行と `task e2e` で使う）
- `cloudflared`（`task https-stack:up` と本番トンネルのタスクで使う。`mise install` で入る）
- `NPM_TOKEN`（tolo-web のビルドで使う。作り方は [docs/setup-for-npm-package.md](docs/setup-for-npm-package.md)。`gh auth token` の値も使える）

## 起動

```bash
cp .env.example .env    # NPM_TOKEN を書く
task up
task fakeidp:up
task tokens
```

`task tokens` は `TENANT_ACCESS_TOKEN`・`GRAPH_ACCESS_TOKEN`・`OBSERVATION_ACCESS_TOKEN` の 3 行を出力する  
この 3 行を `.env` に書き、もう一度 `task up` を実行すると、トークンを読み込んだ `web` が作り直される

| 画面 | URL |
| --- | --- |
| テナントの管理 | `http://test.localhost:3000/management` |
| イベントの管理 | `http://test.localhost:3000/event/fedcba9876543210/management` |

止めるときは、先に `task fakeidp:down` で fake IdP を止めてから `task down` を実行する  
fake IdP がネットワーク `tolo-idp` につながったままだと、そのネットワークを削除できない  
ボリュームも消すときは `task down -- -v` を実行する

## ローカル HTTPS スタック（単一オリジン）

`task https-stack:up` は、実物の IdP を含む全サービスを 1 つの HTTPS ホストの下で起動する  
トンネルは既定で Cloudflare の Quick Tunnel（`*.trycloudflare.com`）を使い、URL を起動のたびに発行する  
Quick Tunnel が使えない場合は、事前に作った名前付きトンネルを `LOCAL_TUNNEL_HOSTNAME` と `LOCAL_TUNNEL_NAME`（または `LOCAL_TUNNEL_ID` / `LOCAL_TUNNEL_TOKEN`）で指定できる

> [!WARNING]
> `task https-stack:up` は既定で Quick Tunnel を使い、インターネットから到達できる HTTPS URL を発行する  
> このスタックは開発・検証用で、固定のログイン情報（`user-123` / `password`）と使い捨てのデータだけを前提にする  
> URL を知った第三者がログインできるため、機密情報や実データを置かず、使わないときは `task https-stack:down` で停止する  
> 公開したくない場合は Cloudflare Access などで入口を制限するか、アクセス制御のある名前付きトンネルを使う

```bash
task https-stack:up
task https-stack:status
task https-stack:down          # ボリュームも消すときは task https-stack:down -- -v
task https-stack:reset         # ボリュームとトンネルの状態も消す
```

名前付きトンネルの例:

```bash
LOCAL_TUNNEL_HOSTNAME=tolo-local.example.com \
LOCAL_TUNNEL_NAME=tolo-local \
task https-stack:up
```

`LOCAL_TUNNEL_TOKEN` で指定する場合、ingress は Cloudflare 側のリモート設定になる。そのトンネルのホストから `http://localhost:18088`（`LOCAL_ORIGIN_PORT`）へ転送するよう設定する

- ホスト名は 1 つだけで、パスで IdP・Gateway・Edge Bridge・Firebase エミュレータ・web に振り分ける
- テナントのサブドメインは `LOCAL_TENANT_SUBDOMAIN` で指定する（既定はホスト名の先頭ラベル）
- Web の URL は `https://<ホスト>/management`、ログインは `user-123` / `password`
- テスト用の固定テナントは `0123456789abcdef`、イベントは `fedcba9876543210`
- `tolo-web` は既定で `../tolo-web` の作業ツリーからイメージをビルドする（`LOCAL_WEB_DIR` で変更、`LOCAL_SKIP_BUILD=1` と `LOCAL_WEB_IMAGE` / `TOLO_WEB_IMAGE` でビルド省略可。`idp` も `LOCAL_IDP_IMAGE` / `TOLO_IDP_IMAGE` で差し替え可）
- ローカルのサービスは 1 つのネットワーク `tolo-local` にまとめ、ホストのポートも既定スタックと重ならないものを使う
  - Gateway `127.0.0.1:18190`、Edge Bridge `127.0.0.1:18787`、Firestore `127.0.0.1:18181`、Firebase Auth `127.0.0.1:19199`、Emulator UI `127.0.0.1:14000`
- 状態とログは `.local/` に保存する（`AUTH_SECRET` と IdP のクライアント secret は初回起動時に生成して `.local/env` に保存する）
- 単一オリジンの tolo-web は、単一ホストの下で固定テナントを扱うモード（`SINGLE_ORIGIN_TENANT_SUBDOMAIN`）に対応している必要がある

## 公開用トンネルと実 IdP スタック

`task prod:up` は production ビルドの `web` と fake IdP のスタックを、1 つのホスト名の Cloudflare Tunnel で公開する  
`task prod:idp:up` は実物の IdP を含むスタックを、ルート・テナントアプリ・IdP の 3 つのホスト名で公開する

```bash
task prod:up
task prod:status
task prod:down

task prod:idp:up
task prod:idp:status
task prod:idp:down
```

どちらのスタックも `.env` に `TUNNEL_TOKEN`・`TUNNEL_HOSTNAME`・`NPM_TOKEN` が必要になる  
`task prod:up` では Cloudflare Tunnel の `TUNNEL_HOSTNAME` から `http://localhost:3000` へ転送し、`task tokens:write` が fake IdP のトークンを `.env` に書き込む

`task prod:idp:up` では次の環境変数も必要になる（secret は `openssl rand -hex 32` などで生成する）  
`task prod:idp:up` 用の tunnel は、`TOLO_ROOT_DOMAIN`・`TOLO_APP_HOST`・`TOLO_IDP_HOST` のホストをすべて `http://localhost:3000` へ転送するよう Cloudflare 側に設定する

| 環境変数 | 内容 |
| --- | --- |
| `TOLO_ROOT_DOMAIN` | ルートドメインのホスト名 |
| `TOLO_APP_HOST` | テナントアプリのホスト名（ルートドメインのサブドメイン） |
| `TOLO_IDP_HOST` | IdP のホスト名（ルートドメインのサブドメイン） |
| `TOLO_WEB_AUTH_SECRET` | Web BFF の認証 secret |
| `TOLO_IDP_CONSOLE_UI_CLIENT_SECRET` | `console-ui` client の secret |
| `TOLO_IDP_SEED_CLIENT_SECRET` | seed 用 client の secret |
| `TOLO_IDP_SERVICE_GATEWAY_CLIENT_SECRET` | Service Gateway の introspection secret |
| `TOLO_IDP_SEED_PASSWORD` | seed ユーザーのパスワード（既定のユーザー名は `user-123`、`TOLO_IDP_SEED_USERNAME` で変更可） |

`task idp:seed` は固定の seed ユーザー（`sub` は `71c68dc1-2c72-45ac-a191-1c47c1551011`）にテナント所属を作る  
この公開スタックは IdP の `dev-native` プロファイルと seed ユーザーを使う検証用の構成なので、外部に公開するときは Cloudflare Access などで入口を制限する

## compose ファイル

構成は、`compose.yml` にサービスごとのオーバーライドを重ねて作る  
`Taskfile.yml` は、`COMPOSE_FILE` が未設定なら `compose.yml`・`compose.tm.yml`・`compose.ga.yml`・`compose.obs.yml`・`compose.op.yml`・`compose.flow.yml`・`compose.edge.yml`・`compose.guest.yml`・`compose.rt.yml`・`compose.notification.yml`・`compose.web.yml` を重ねる  
プロジェクト名は `tolo` である

| ファイル | 加えるもの |
| --- | --- |
| `compose.yml` | `keygen`、Service Gateway（`server`、ホストの 8080）、NATS JetStream（`nats`）、中継の jetstream-http-push（`push-relay`） |
| `compose.tm.yml` | Tenant Management とその DB・マイグレーション・固定テナントの seed |
| `compose.ga.yml` | Graph Authoring とその DB・マイグレーション |
| `compose.obs.yml` | Observation とその DB・マイグレーション |
| `compose.op.yml` | Operation とその DB・マイグレーション |
| `compose.flow.yml` | Flow Control と、profile `runn` の `runn` |
| `compose.edge.yml` | Firebase Emulator（ホストの 8081・9099・4000）と edge-bridge（ホストの 8787）。エミュレータは `firebase-emulator/` からビルドする |
| `compose.guest.yml` | Guest Service とその DB・マイグレーション |
| `compose.rt.yml` | Realtime とその DB・マイグレーション。`compose.edge.yml` の Firebase Emulator を使う |
| `compose.notification.yml` | Notification とその DB・マイグレーション |
| `compose.web.yml` | tolo-web の `dev` ターゲット（ホストの 3000）。`compose.edge.yml` と `NPM_TOKEN` が要る |
| `compose.idp.yml` | 実物の IdP（tolo-idp）と ingress（ホストの 80 番）。`compose.tm.yml` が要る。`server` はホストの 18090 に移る |
| `compose.idp-web.yml` | tolo-web を実物の IdP につなぐ。`compose.web.yml` と `compose.idp.yml` が要る |
| `compose.local.yml` | ローカル HTTPS の単一オリジンスタック（`task https-stack:up`）。IdP・Gateway・Edge Bridge・Firebase Emulator・web を 1 ホストにまとめる |
| `compose.prod.yml` | production ターゲットの `web`、ループバックへの公開、`restart` ポリシー |
| `compose.tunnel.yml` | `task prod:up` 用の `tunnel-proxy`（web・Firebase Emulator・Gateway・Edge Bridge を 1 ホストに振り分ける） |
| `compose.idp-public.yml` | 公開実 IdP スタックのホスト名・リダイレクト URI・必須 secret・seed ユーザー |
| `compose.tunnel-idp.yml` | `task prod:idp:up` 用の `tunnel-proxy`（ルート・アプリ・IdP のホストを振り分ける） |
| `compose.o11y.yml` | Jaeger を起動し、`server` と `push-relay` のトレースを Jaeger へ送る |
| `compose.o11y-services.yml` | `compose.yml` 以外の既定のファイルにあるサービスのトレースを Jaeger へ送る。既定の構成と `compose.o11y.yml` が要る |

`firebase-emulator/firestore.rules` は、Edge Bridge Service のシグナリング文書と Realtime の最終更新 ID 文書（`deliveryNotifications`）のルールを合わせた、本番の Firebase プロジェクトと同じ内容にする  
tolo-edge-bridge と tolo-realtime は、それぞれ自分のサービスの分だけのルールを持つ。どちらかのルールを変えたら、このファイルも合わせて変える  
エミュレータのイメージはこのディレクトリからビルドするので、ルールを変えたら `task up -- --build` で作り直す

`web` には `GATEWAY_URL=http://server:8080` と `SIGNALING_URL=http://edge-bridge:8787` を渡し、API のモックを無効にしてある  
ログインは固定のトークンを使う tolo-web のモック（`AUTH_MOCKING=enabled`）で済ませる  
`web` は招待の受諾とオンボーディングで使う `registration` のトークンを fake IdP から取るため、ネットワーク `tolo-idp` にも参加する

Operation と Observation は、情報更新の push を NATS JetStream へ publish する  
ストリームは Operation と Observation が起動時に作り、保存期限は両方に渡す `NATS_STREAM_MAX_AGE`（`24h`）で決まる  
`push-relay` は JetStream から読み、`config/push/subscriptions.json` の購読ごとに受信エンドポイントへ `POST` する  
購読の宛先は、`guest-status` と `guest-messages` が Guest Service（`guest`）、`realtime-delivery` が Realtime（`realtime`）の `/push/<トピック>` である  
Notification（`notification`）は `PUSH_LOG_ONLY=true` で動かし、プッシュ通知を FCM へ送らずにログに出す。FCM にはエミュレータがないためである  
`nats` に届くのは `operation`・`observation`・`push-relay` だけで、`guest` と `realtime` の 8080 に届くのは `server` と `push-relay` だけである  
`operation` と `observation` は、`push-relay` の `/readyz` が 200 を返してから起動する。購読に届くのは consumer を作った後に publish されたメッセージだけだからである

## トレースの確認（Jaeger）

既定の構成に `compose.o11y.yml` と `compose.o11y-services.yml` を重ねると、Jaeger が起動し、各サービスがトレースを Jaeger へ送る  
止めるときも同じ `COMPOSE_FILE` で `task down` を実行する

```bash
export COMPOSE_FILE=compose.yml:compose.tm.yml:compose.ga.yml:compose.obs.yml:compose.op.yml:compose.flow.yml:compose.edge.yml:compose.guest.yml:compose.rt.yml:compose.notification.yml:compose.web.yml:compose.o11y.yml:compose.o11y-services.yml
task up
```

Jaeger UI は `http://localhost:16686` で開く  
トレースを送るのは `server`・`push-relay`・`tenant-management`・`graph-authoring`・`observation`・`operation`・`edge-bridge`・`guest`・`realtime`・`notification`・`web` である  
`flow-control` と `idp` は OTLP でトレースを送る機能を持たないので、送り先を設定していない  
Jaeger は各サービスがすでに参加しているネットワークに加わるだけで、サービス同士の到達性は変えない  
Gateway は受け取った `traceparent` を引き継がないので、`web` のトレースと、Gateway から後段へ続くトレースは別のトレースになる

## イメージの差し替え

各サービスのイメージは環境変数で差し替えられる  
別のリポジトリで手元にビルドしたイメージを、この環境で試すときに使う

| 環境変数 | サービス | 既定 |
| --- | --- | --- |
| `TOLO_GATEWAY_IMAGE` | `server` | ghcr に公開された tolo-service-gateway のイメージ（タグで固定） |
| `TOLO_PUSH_RELAY_IMAGE` | `push-relay` | ghcr に公開された jetstream-http-push のイメージ（タグで固定） |
| `TOLO_TM_IMAGE` | `tenant-management` | ghcr に公開された tolo-tenant-management のイメージ（タグで固定） |
| `TOLO_TM_MIGRATE_IMAGE` | `tenant-management-migrate` | ghcr に公開された tolo-tenant-management のイメージ（タグで固定） |
| `TOLO_GA_IMAGE` | `graph-authoring` | ghcr に公開された tolo-graph-authoring のイメージ（タグで固定） |
| `TOLO_GA_MIGRATE_IMAGE` | `graph-authoring-migrate` | ghcr に公開された tolo-graph-authoring のイメージ（タグで固定） |
| `TOLO_OBS_IMAGE` | `observation` | ghcr に公開された tolo-observation のイメージ（タグで固定） |
| `TOLO_OBS_MIGRATE_IMAGE` | `observation-migrate` | ghcr に公開された tolo-observation のイメージ（タグで固定） |
| `TOLO_OP_IMAGE` | `operation` | ghcr に公開された tolo-operation のイメージ（タグで固定） |
| `TOLO_OP_MIGRATE_IMAGE` | `operation-migrate` | ghcr に公開された tolo-operation のイメージ（タグで固定） |
| `TOLO_GUEST_IMAGE` | `guest` | ghcr に公開された tolo-guest のイメージ（タグで固定） |
| `TOLO_GUEST_MIGRATE_IMAGE` | `guest-migrate` | ghcr に公開された tolo-guest のイメージ（タグで固定） |
| `TOLO_RT_IMAGE` | `realtime` | ghcr に公開された tolo-realtime のイメージ（タグで固定） |
| `TOLO_RT_MIGRATE_IMAGE` | `realtime-migrate` | ghcr に公開された tolo-realtime のイメージ（タグで固定） |
| `TOLO_NOTIFICATION_IMAGE` | `notification` | ghcr に公開された tolo-notification のイメージ（タグで固定） |
| `TOLO_NOTIFICATION_MIGRATE_IMAGE` | `notification-migrate` | ghcr に公開された tolo-notification のイメージ（タグで固定） |
| `TOLO_FLOW_IMAGE` | `flow-control` | ghcr に公開された tolo-flow-control のイメージ（タグで固定） |
| `TOLO_EDGE_BRIDGE_IMAGE` | `edge-bridge` | ghcr に公開された tolo-edge-bridge のイメージ（タグで固定） |
| `TOLO_FIREBASE_EMULATOR_IMAGE` | `firebase-emulator` | このリポジトリの `firebase-emulator/` からビルド |
| `TOLO_WEB_IMAGE` | `web` | tolo-web の固定コミットからビルド |
| `TOLO_IDP_IMAGE` | `idp`（`compose.idp.yml` / `compose.local.yml`） | ghcr の native ビルドの固定した版 |

各サービスは、リリースで ghcr に公開されたイメージを `sha-<コミットの先頭 7 桁>` のタグで固定して使う  
手元にそのタグのイメージがなければ、`docker compose up` が ghcr から取得する（`pull_policy: missing`）  
バージョンを上げるときは、`compose*.yml` のタグと git URL のコミットをそろえて書き換える  
tolo-idp はバージョンと digest で固定し、git URL を持たない  
tolo-web と Firebase Emulator は公開したイメージがないので、ソースからビルドする

git URL のビルドコンテキストは、手元でソースからビルドするためのものである  
`docker compose up --build`（`task up -- --build`）を実行すると git からビルドし直し、固定したタグを手元のイメージで上書きする  
ghcr のイメージに戻すときは、`docker image rm` で手元のイメージを消してから `task up` を実行する  
`TOLO_*_IMAGE` が手元のイメージを指すときは、そのイメージをそのまま使う  
手元でビルドしたイメージを使うときは `--build` を付けない

E2E（`.github/workflows/e2e.yml`）は、リリース済みのイメージだけで動かす  
Firebase Emulator だけをビルドしてから `task up -- --no-build` で起動するので、公開されていないタグがあると起動の段階で失敗する  
E2E のために、リリース前のコミットをソースからビルドすることはしない

## 固定のテナントとイベント

Web から使うテナントとイベントは固定してある

| 環境変数 | 既定 | 内容 |
| --- | --- | --- |
| `TOLO_TENANT_ID` | `0123456789abcdef` | テナントの ID |
| `TOLO_TENANT_SUBDOMAIN` | `test` | テナントのサブドメイン |
| `TOLO_EVENT_ID` | `fedcba9876543210` | イベントの ID |
| `TOLO_OWNER_SUB` | `user-owner` | 所有者の `sub` |

`tenant-management-seed` が `config/seed/tenant-management.sql` でこれらを Tenant Management の DB に入れ、`tenant-management` は seed の後に起動する  
seed は何度実行しても同じ結果になる  
Web の URL のホストにはサブドメインを使い、固定のテナントは `<TOLO_TENANT_SUBDOMAIN>.localhost`（既定は `test.localhost`）で開く  
サブドメインは Tenant Management が持ち、匿名の `ResolveTenantSubdomain` でテナントの ID に引ける  
SQL は固定した tolo-tenant-management のコミット（`a685399`）のスキーマに合わせて書いてあるので、そのコミットを変えるときは SQL も直す

## 招待の受諾

tolo-web のモックは、テナントのホストへの要求を `AUTH_MOCK_USER_ID` のユーザー（既定は `user-owner`）からの要求として扱う  
オーナーはすでにテナントに所属しているので、招待の受諾は `web` を別のユーザーで作り直して確かめる

1. `http://test.localhost:3000/management/members` で招待 URL を作る
2. `AUTH_MOCK_USER_ID=user-invitee task up` で、`web` を `user-invitee` として作り直す
3. 招待 URL を開き、「参加する」を押す。参加すると `/management` へ移る
4. `task up` で `web` を `user-owner` に戻し、メンバーの一覧に招待した表示名のスタッフが出ることを確かめる

モックのトークン（`task tokens`）は固定のテナントとイベントに結び付いているので、受諾したユーザーとしてほかのテナントは操作できない

## fake IdP

tolo-idp が追いつくまでは、開発用の fake IdP でトークンを発行する  
fake IdP は暫定なので、Docker Compose には含めず `task fakeidp:up` で手動で起動する  
`task fakeidp:up` は ghcr に公開された tolo-service-gateway の fake IdP（`tolo-fakeidp:sha-91f4f63`）を取得し、`docker run` でネットワーク `tolo-idp` に別名 `fakeidp` で参加させる  
ホストからは `http://localhost:8082` で届く  
失効照会の secret は、`keygen` が書いた名前付きボリューム `tolo-idp-introspection` から読む

ネットワーク `tolo-idp` とボリューム `tolo-idp-introspection` の名前はプロジェクト名によらず固定なので、fake IdP を使えるのは一度に 1 つのプロジェクトだけである

トークンは `task tokens` で手動で発行する  
固定のテナントとイベントに対して、決まった claim と 24 時間の有効期限で発行する

fake IdP は起動のたびに署名鍵を作り直す  
fake IdP を起動し直したら、`task tokens` でトークンを発行し直し、`.env` を書き換えて `task up` を実行する  
Gateway と edge-bridge は JWKS を最大 5 分キャッシュするため、新しいトークンが通るまで最大 5 分かかることがある

## ESP32 カメラの e2e

`task camera:e2e` は、ESP32 の実機を使わずに、カメラのデバイス認可から signaling の接続までを通しで確かめる  
`compose.idp.yml`・`compose.idp-web.yml`・`compose.tm.yml` を使い、実物の IdP・Tenant Management・認証 DB と、実物の IdP につないだ tolo-web の BFF で確かめる  
IdP は `compose.idp.yml` で固定した公開イメージを使う。カメラ client（`esp-camera`・`observation-connection`）は edge-bridge の既定値を使う

```bash
task down
task fakeidp:down
TOLO_WEB_IMAGE=ghcr.io/pj-hoakari/tolo-web:sha-a039efb task camera:e2e
```

実物の IdP は ingress の 80 番と、固定名のネットワーク `tolo-idp` を使う  
メインの `tolo` スタックと fake IdP が動いていると衝突するため、先に止める

各サービスのイメージは compose ファイルの既定値を使う。`TOLO_GATEWAY_IMAGE`・`TOLO_OBS_IMAGE`・`TOLO_OBS_MIGRATE_IMAGE`・`TOLO_EDGE_BRIDGE_IMAGE` などを渡すと、そのイメージに差し替える  
`TOLO_WEB_IMAGE` を渡さないときは、`compose.web.yml` の固定コミットから `NPM_TOKEN` でビルドする

`COMPOSE_FILE` は `compose.yml:compose.tm.yml:compose.idp.yml:compose.obs.yml:compose.edge.yml:compose.web.yml:compose.idp-web.yml`、プロジェクト名は `tolo-camera-e2e` である  
スタッフは実物の IdP の開発用 seed ユーザー（`user-123`）で、`compose.idp.yml` が `tenant-management-seed` の所有者をその `sub` にする

確認する内容は次のとおりである

1. 実物の IdP から、スタッフの `tenant_access` と `event_access` を Authorization Code + PKCE + Token Exchange で取る。これらは Gateway と IdP を直接呼ぶときに使う
2. Observation に観測ページ端末を登録し、`kind=CAMERA` の端末を観測ページに紐づける。観測点を持たないページにもカメラを登録でき、カメラが観測点を持たず、`ListEdgeDevices` が観測ページとの紐づけを返すことを確かめる
3. `esp-camera` の Device Authorization を開始して `authorization_pending` を確かめ、IdP の BFF エンドポイントで承認する。得た `event_access` が `events.stream` と `edge_device_id` を持つことを確かめる
4. カメラのトークンで Edge Bridge の `IssueFirestoreToken` を呼び、カスタムトークンに `edge_device_id` があり `session_id` がないことを確かめる
5. スタッフとして BFF にログインし、`observation-connection` に観測ページからの接続を認可する。そのセッションで tolo-web の `signaling.requestCameraConnection` を呼び、返るカスタムトークンがカメラの `edge_device_id` とセッションに束縛されていることを確かめる。紐づけのないカメラは Edge Bridge に届く前に拒否される
6. Firebase Auth と Firestore のエミュレータで、カメラと接続用のトークンが一致するパスを読み書きできることを確かめる
7. tolo-web の `camera.revokeDeviceAuthorization` でデバイス認可と接続の委任を失効させ、カメラの Refresh Token が `invalid_grant` になること、認可し直すまで接続できないことを確かめる

Firestore のパス束縛ルール（`edge_device_id` / `session_id` と文書パスの照合）は、この E2E とは別に扱う  
観測ページのマシンセッションは `task machine:e2e` で扱い、このスクリプトには含めない

スタックは終了時に `docker compose down -v` で消える  
残して調べたいときは `KEEP_STACK=1 task camera:e2e` を使い、あとから `task camera:down -- -v` で消す  
失敗した要求の本文は、既定ではトークンを含みうるため出さない。`CAMERA_E2E_DEBUG=1` を付けたときだけ表示する

ホストのポートは次の値を使う

| サービス | URL |
| --- | --- |
| IdP | `http://auth.tolo.localhost` |
| Service Gateway | `http://localhost:18090` |
| Edge Bridge | `http://localhost:8787` |
| Firestore エミュレータ | `http://localhost:8081` |
| Firebase Auth エミュレータ | `http://localhost:9099` |
| tolo-web | `http://test.tolo.localhost`（ingress 経由） |

BFF のセッションは、実物の IdP へのログインで作る。セッションの Cookie は `Secure` 付きのため、`task machine:e2e` と同じく、スクリプトがホストごとに持って送る

## 観測ページのマシンセッションの e2e

`task machine:e2e` は、観測ページの端末のセットアップを、実物の IdP と tolo-web の BFF を使って通しで確かめる  
`compose.yml`・`compose.tm.yml`・`compose.idp.yml`・`compose.obs.yml`・`compose.edge.yml`・`compose.web.yml`・`compose.idp-web.yml` を使い、プロジェクト名は `tolo-machine-session-e2e` である

```bash
task down
task fakeidp:down
TOLO_WEB_IMAGE=ghcr.io/pj-hoakari/tolo-web:sha-a039efb task machine:e2e
```

`TOLO_WEB_IMAGE` を渡さないときは、`compose.web.yml` の固定コミットから `NPM_TOKEN` でビルドする  
ingress がホストの 80 番を使うので、カメラの e2e のスタックなど、80 番を使うものは先に止める

ブラウザの代わりに curl で、ログイン画面を開かずに IdP の `/api/login` を呼ぶ  
セッションの Cookie は `Secure` 付きで、curl の Cookie jar は `http://*.tolo.localhost` ではそれを保存しないため、スクリプトがホストごとに持って送る

確認する内容は次のとおりである

1. スタッフとして BFF からログインする。セッションが認証 DB にあり、管理画面を開けること、IdP がログインを求めずに認可コードを出すことを確かめる
2. 観測ページの端末を登録し、スタッフで console の手続き（`observation.listEdgeDevices`）を呼べることを確かめる
3. 同じブラウザで発行 URL のセットアップ（`/api/auth/machine/start`）を通す。カメラの接続の委任（`observation-connection`）のあと、`edge-page` の認可が `prompt=login` でログインを求め、handoff と `end_session_endpoint` を経て観測ページに戻る
4. ブラウザのスタッフのセッションが消え、そのページのマシンのセッションに置き換わったこと、`machineSetupRecord` にページとスタッフの `sub` の記録が 1 件あることを確かめる。古いスタッフの Cookie では管理画面からログインへ戻される
5. マシンのセッションで、観測ページに許された手続き（`observation.listObservationPoints`）は通り、console の手続きは `403` になることを確かめる
6. IdP が再びログインを求めることを確かめる

`edge-page` と `observation-connection` の client は tolo-idp の dev プロファイルにあり、`config/idp/console-ui.yaml` で `http://tolo.localhost` の `redirect_uri` に差し替えている。secret は `TOLO_IDP_SEED_CLIENT_SECRET`（既定 `secret`）の値である

スタックは終了時に `docker compose down -v` で消える。残して調べたいときは `KEEP_STACK=1` を付ける。残したスタックは、次の実行の最初に消えるほか、`docker compose -p tolo-machine-session-e2e down -v` で消せる  
失敗した要求の本文は、`MACHINE_SESSION_E2E_DEBUG=1` を付けたときだけ表示する

## タスク

| タスク | 内容 |
| --- | --- |
| `task up` | `COMPOSE_FILE` のサービスを `docker compose up -d --wait` で起動する |
| `task down` | サービスを止める。`task down -- -v` でボリュームも消す |
| `task https-stack:up` | 実物の IdP を含む全サービスを単一の HTTPS トンネルホストで起動する |
| `task https-stack:down` | ローカル HTTPS スタックとトンネルを止める。`task https-stack:down -- -v` でボリュームも消す |
| `task https-stack:status` | ローカル HTTPS スタックとトンネルの状態と疎通を表示する |
| `task https-stack:logs` | ローカル HTTPS スタックのログを追う。cloudflared のログはパスを表示する |
| `task https-stack:reset` | ローカル HTTPS スタックを止め、ボリュームと `.local/` を消す |
| `task fakeidp:up` | fake IdP を起動する。`task up` の後に実行する |
| `task fakeidp:down` | fake IdP を止める。発行したトークンは使えなくなる |
| `task tokens` | Web 用のトークンを `.env` の行の形で出力する |
| `task tokens:write` | `.env` の Web 用トークンを有効なものに更新する。`FORCE=1` で再生成する |
| `task tunnel:up` / `down` / `status` / `logs` / `url` | ホストの `cloudflared` を起動・停止・確認する |
| `task prod:up` / `down` / `status` / `logs` / `build` | production ビルドの `web` と fake IdP のスタックを起動・操作する |
| `task prod:idp:up` / `down` / `status` | 実物の IdP を含むスタックを公開ホスト名で起動・操作する |
| `task idp:seed` | 公開実 IdP スタックの固定ユーザーにテナント所属を seed する |
| `task e2e` | オンボーディング・招待の受諾・固定テナントのサブドメイン・Graph Authoring・Observation・Operation の確認、到達性の確認、Gateway のログにトークンが出ていないかの確認を実行する |
| `task camera:e2e` | ESP32 カメラのデバイス認可から signaling の接続までを、実物の IdP・Tenant Management・認証 DB・Observation・Edge Bridge・Web BFF で確認する |
| `task camera:down` | カメラ e2e 用のスタックを止める。`task camera:down -- -v` でボリュームも消す |
| `task machine:e2e` | 観測ページの端末のセットアップを、実物の IdP と tolo-web の BFF で確認する |
| `task proposal` | runn の `integration-proposal.yml` で、Flow Control が迂回の提案を保存するまで計測値を送る |

GitHub Actions の `E2E`（`.github/workflows/e2e.yml`）は、PR と `develop` への push のたびに、`compose.web.yml` を除いた構成で `task up`・`task fakeidp:up` を実行し、Gateway の `/readyz` を待ってから `task e2e` を実行する  
同じワークフローのジョブ `machine-session-e2e` と `camera-e2e` は、`compose.web.yml` で固定したコミットの公開イメージ（`ghcr.io/pj-hoakari/tolo-web:sha-<コミット>`）を `TOLO_WEB_IMAGE` に渡して、それぞれ `task machine:e2e` と `task camera:e2e` を実行する

## ドキュメント

- [実在の Tenant Management での開発](docs/dev_tenant_management.md)
- [Graph Authoring からのサービス間呼び出しの確認](docs/dev_graph_authoring.md)
- [Observation からのサービス間呼び出しの確認](docs/dev_observation.md)
- [Operation への提案の配信の確認](docs/dev_operation.md)
- [提案機構の結合環境](docs/dev_integration.md)
- [実物の IdP での開発](docs/dev_real_idp.md)
- [NPM パッケージ用の開発環境セットアップ](docs/setup-for-npm-package.md)
