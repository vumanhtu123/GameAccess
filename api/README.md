# GameAccess API/admin

Cloudflare Worker + D1. HTML/JS/CSS nằm trong `worker/assets.js`; `scripts/build.py` tạo Worker tự chứa assets tại `dist/server/index.js`.

```bash
npm test
npm run dev
```

Preview: http://127.0.0.1:8792, mật khẩu fixture local `local-preview-admin-key-test-only`. Database preview nằm trong `.local/`; không dùng dữ liệu/secret production.

```bash
cp .openai/hosting.example.json .openai/hosting.json
npm run build
npm run validate
```

Template project ID chỉ dành cho build local; điền ID dự án của bạn trước khi dùng Sites. Với Worker/D1 riêng, xem `wrangler.example.jsonc`. Chạy migration có thứ tự trong `drizzle/`; không sửa migration đã áp dụng lên database có dữ liệu.

Yêu cầu: Node.js 22.5+, Python 3.9+, Bash; bộ test hiện tại không có npm dependencies.

Tài liệu: [README gốc](../README.md), [API](../docs/API.md), [Kiến trúc](../docs/ARCHITECTURE.md), [Triển khai](../docs/DEPLOYMENT.md), [Secret](../SECURITY.md).
