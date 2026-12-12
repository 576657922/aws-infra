// 阶梯加压：10 → 30 → 60 个虚拟用户，看 Auto Scaling 什么时候开始扩、什么时候扩完，
// 以及这期间 p95 响应时间和错误率怎么变。
// 跑之前先把 WAF 限速临时调高（见 loadtest/README.md），否则测到的是 WAF 不是应用。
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
  // 9 成读、1 成写，和一般 Web 应用差不多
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
