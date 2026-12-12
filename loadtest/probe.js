// 障害試験中にずっと動かしておく探針: 毎秒 GET /health 5 回 + POST /db 5 回。
// --out csv で各リクエストの時刻とステータスを残し、何秒目から失敗して何秒目に戻ったかを後で計算する。
import http from 'k6/http';
import { check } from 'k6';

const BASE_URL = __ENV.BASE_URL || 'https://dev.chinnhouhou.com';
const DURATION = __ENV.DURATION || '15m';

export const options = {
  scenarios: {
    health: {
      executor: 'constant-arrival-rate',
      exec: 'health',
      rate: 5,
      timeUnit: '1s',
      duration: DURATION,
      preAllocatedVUs: 10,
      maxVUs: 50,
    },
    write: {
      executor: 'constant-arrival-rate',
      exec: 'write',
      rate: 5,
      timeUnit: '1s',
      duration: DURATION,
      preAllocatedVUs: 10,
      maxVUs: 50,
    },
  },
};

const params = (name) => ({ tags: { name }, timeout: '10s' });

export function health() {
  const res = http.get(`${BASE_URL}/health`, params('GET /health'));
  check(res, { 'health 200': (r) => r.status === 200 });
}

export function write() {
  const res = http.post(
    `${BASE_URL}/db`,
    JSON.stringify({ note: 'probe' }),
    Object.assign(params('POST /db'), { headers: { 'Content-Type': 'application/json' } }),
  );
  check(res, { 'write 201': (r) => r.status === 201 });
}
