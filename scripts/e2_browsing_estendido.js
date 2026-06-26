import http from 'k6/http';
import { check, sleep, group } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const homeLatency = new Trend('latency_home');
const newProductsLatency = new Trend('latency_new_products');
const bestSellersLatency = new Trend('latency_best_sellers');
const productDetailLatency = new Trend('latency_product_detail');
const searchLatency = new Trend('latency_search');
const errorRate = new Rate('errors');

export const options = {
  stages: [
    { duration: '1m', target: 50 },
    { duration: '5m', target: 50 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    http_req_duration: ['p(95)<3000'],
    errors: ['rate<0.1'],
  },
  noVUConnectionReuse: true,
};

const BASE_URL = 'http://localhost:8080/tpcw';
const NUM_ITEMS = 1000;

function randomItemId() {
  return Math.floor(Math.random() * NUM_ITEMS) + 1;
}

const SUBJECTS = [
  'ARTS', 'BIOGRAPHIES', 'BUSINESS', 'CHILDREN',
  'COMPUTERS', 'COOKING', 'HEALTH', 'HISTORY',
  'HOME', 'HUMOR', 'LITERATURE', 'MYSTERY',
  'NON-FICTION', 'PARENTING', 'POLITICS', 'REFERENCE',
  'RELIGION', 'ROMANCE', 'SELF-HELP', 'SCIENCE-NATURE',
  'SCIENCE-FICTION', 'SPORTS', 'YOUTH', 'TRAVEL',
];

function randomSubject() {
  return SUBJECTS[Math.floor(Math.random() * SUBJECTS.length)];
}

function isError(status) {
  return status < 200 || status >= 400;
}

function thinkTime() {
  const t = -Math.log(Math.random()) * 7;
  sleep(Math.max(0.5, Math.min(t, 60)));
}

export default function () {
  const roll = Math.random();

  if (roll < 0.29) {
    group('Home', function () {
      const res = http.get(`${BASE_URL}/TPCW_home_interaction`);
      homeLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'home status 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.49) {
    group('New Products', function () {
      const subject = randomSubject();
      const res = http.get(`${BASE_URL}/TPCW_new_products_servlet?subject=${encodeURIComponent(subject)}`);
      newProductsLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'new products status 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.60) {
    group('Best Sellers', function () {
      const subject = randomSubject();
      const res = http.get(`${BASE_URL}/TPCW_best_sellers_servlet?subject=${encodeURIComponent(subject)}`);
      bestSellersLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'best sellers status 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.83) {
    group('Product Detail', function () {
      const itemId = randomItemId();
      const res = http.get(`${BASE_URL}/TPCW_product_detail_servlet?I_ID=${itemId}`);
      productDetailLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'product detail status 200': (r) => r.status === 200 });
    });

  } else {
    group('Search', function () {
      const subject = randomSubject();
      const res = http.get(`${BASE_URL}/TPCW_search_request_servlet?search_type=subject&search_string=${encodeURIComponent(subject)}`);
      searchLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'search status 200': (r) => r.status === 200 });
    });
  }

  thinkTime();
}
