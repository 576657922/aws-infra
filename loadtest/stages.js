// 段階的に負荷を上げる（10 → 30 → 60 VU）。Auto Scaling がいつ始まりいつ終わるか、
// その間の p95 応答時間とエラー率がどう変わるかを見る。
// 実行前に WAF のレート制限を一時的に上げる（loadtest/README.md 参照）。上げないとアプリではなく WAF を測ることになる。
import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE_URL = __ENV.BASE_URL || 'https://dev.chinnhouhou.com';

export const options = {
  stages: [
    { duration: '1m', target: 10 },
    { duration: '3m', target: 10 },
    { duration: '1m', target: 30 },
    { duration: '3m', target: 30 },
    { duration: '1m', target: 60 },
    { duration: '5m', target: 60 },
    { duration: '1m', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],
    'http_req_duration{name:GET /db}': ['p(95)<800'],
  },
};

export default function () {
  // 読み 9 割・書き 1 割（一般的な Web アプリ程度）
  if (Math.random() < 0.1) {
    const res = http.post(
      `${BASE_URL}/db`,
      JSON.stringify({ note: `k6-${__VU}-${__ITER}` }),
      { headers: { 'Content-Type': 'application/json' }, tags: { name: 'POST /db' } },
    );
    check(res, { 'POST 201': (r) => r.status === 201 });
  } else {
    const res = http.get(`${BASE_URL}/db`, { tags: { name: 'GET /db' } });
    check(res, { 'GET 200': (r) => r.status === 200 });
  }
  sleep(1);
}
