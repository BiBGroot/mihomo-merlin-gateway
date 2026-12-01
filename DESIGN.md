# Gateway operations console

## Purpose

An operator-facing management UI, optimized for scanning state and changing configuration deliberately. This replaces the previous Apple-inspired open-page layout.

## Layout

Desktop uses a 192px navy navigation rail, a compact persistent status strip, and one workspace at a time. The six workspaces are Observability, Devices, Routing, Quality, Sources, and Audit. Sources groups manual servers, subscriptions and rule providers. Mobile uses the same navigation links in a horizontally scrollable sticky header. Configuration fields stay mounted across navigation; navigation never applies configuration.

## Tokens

- Canvas: `#eef1f5`; panel: white; line: `#d7dde5`.
- Navigation: `#172331`; selected navigation and primary action: `#2463c7`.
- Text: `#202c3b`; secondary: `#566678`; success: `#14764a`; failure: `#ab301e`.
- System UI typography: Segoe UI / Microsoft YaHei / Arial, 14px body, 12–13px labels, 20px section headings.
- Four-pixel control and panel corners, 24px desktop panel padding, 16px mobile panel padding.

## Interaction

Semantic navigation links use `aria-current=page`, visible focus and an underlined selected label. Configuration-only Save & apply stays separate from observation. Tables scroll within their regions. No synthetic charts, decorative animations or invented traffic totals. Current-connection scope remains visible beside traffic statistics.

## Verification

Local fixture rendering was checked at 1440x1000 desktop and 390x844 mobile, in English and Chinese. Navigation, retained unsaved fields and overflow were checked without sending production write requests. A generated operations-console concept guided palette, rail, density, table framing and controls; existing DNS and device-data-plane sections remain available below the primary traffic view. No claim is made that fixture values measure production traffic.
