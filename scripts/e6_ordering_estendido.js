import http from 'k6/http';
import { check, sleep, group } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const homeLatency = new Trend('latency_home');
const newProductsLatency = new Trend('latency_new_products');
const bestSellersLatency = new Trend('latency_best_sellers');
const productDetailLatency = new Trend('latency_product_detail');
const searchLatency = new Trend('latency_search');
const cartLatency = new Trend('latency_shopping_cart');
const buyReqLatency = new Trend('latency_buy_request');
const buyConfLatency = new Trend('latency_buy_confirm');
const orderInquiryLatency = new Trend('latency_order_inquiry');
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

const CUSTOMER_NAMES = [
  'OG','AL','RI','RE','SE','AT','UL','IN','NG',
  'OGBA','OGOG','OGAL','OGRI','OGRE','OGSE','OGAT','OGUL','OGIN','OGNG',
  'ALBA','ALOG','ALAL','ALRI','ALRE','ALSE','ALAT','ALUL','ALIN','ALNG',
  'RIBA','RIOG','RIAL','RIRI','RIRE','RISE','RIAT','RIUL','RIIN','RING',
  'REBA','REOG','REAL','RERI','RERE','RESE','REAT','REUL','REIN','RENG',
  'SEBA','SEOG','SEAL','SERI','SERE','SESE','SEAT','SEUL','SEIN','SENG',
];
const NUM_CUSTOMERS = CUSTOMER_NAMES.length;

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

function extractShoppingId(body) {
  const m = body.match(/SHOPPING_ID=(\d+)/);
  return m ? m[1] : null;
}

function extractCId(body) {
  const m = body.match(/name="C_ID" value="(\d+)"/);
  return m ? m[1] : null;
}

function buildCart() {
  const itemId = randomItemId();
  const res = http.get(`${BASE_URL}/TPCW_shopping_cart_interaction?ADD_FLAG=Y&I_ID=${itemId}`);
  cartLatency.add(res.timings.duration);
  const failed = isError(res.status);
  errorRate.add(failed ? 1 : 0);
  check(res, { 'cart 200': (r) => r.status === 200 });
  if (failed) return null;
  const sid = extractShoppingId(res.body);
  if (!sid) {
    errorRate.add(1);
    return null;
  }
  return sid;
}

function doBuyReq(shoppingId, uname, passwd) {
  const res = http.get(`${BASE_URL}/TPCW_buy_request_servlet?RETURNING_FLAG=Y&UNAME=${uname}&PASSWD=${passwd}&SHOPPING_ID=${shoppingId}`);
  buyReqLatency.add(res.timings.duration);
  const failed = isError(res.status);
  errorRate.add(failed ? 1 : 0);
  check(res, { 'buy request 200': (r) => r.status === 200 });
  if (failed) return null;
  const cId = extractCId(res.body);
  if (!cId) {
    errorRate.add(1);
    return null;
  }
  return cId;
}

function doBuyConfirm(shoppingId, cId) {
  const res = http.get(`${BASE_URL}/TPCW_buy_confirm_servlet?SHOPPING_ID=${shoppingId}&C_ID=${cId}&CC_TYPE=Visa&CC_NUMBER=4111111111111111&CC_NAME=Test+User&CC_EXPIRY=12/01/2028&SHIPPING=AIR`);
  buyConfLatency.add(res.timings.duration);
  const ok = !isError(res.status) && res.body.indexOf('Order Confirmed') !== -1;
  errorRate.add(ok ? 0 : 1);
  check(res, { 'buy confirm ok': (r) => r.status === 200 && r.body.indexOf('Order Confirmed') !== -1 });
}

function doOrderInquiry(uname, passwd) {
  const res = http.get(`${BASE_URL}/TPCW_order_inquiry_servlet?RETURNING_FLAG=Y&UNAME=${uname}&PASSWD=${passwd}`);
  orderInquiryLatency.add(res.timings.duration);
  const failed = isError(res.status);
  errorRate.add(failed ? 1 : 0);
  check(res, { 'order inquiry 200': (r) => r.status === 200 });
}

export default function () {
  const customer = CUSTOMER_NAMES[(__VU - 1) % NUM_CUSTOMERS];
  const uname = customer;
  const passwd = customer.toLowerCase();
  const roll = Math.random();

  if (roll < 0.12) {
    group('Home', function () {
      const res = http.get(`${BASE_URL}/TPCW_home_interaction`);
      homeLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'home 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.18) {
    group('New Products', function () {
      const subject = randomSubject();
      const res = http.get(`${BASE_URL}/TPCW_new_products_servlet?subject=${encodeURIComponent(subject)}`);
      newProductsLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'new products 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.22) {
    group('Best Sellers', function () {
      const subject = randomSubject();
      const res = http.get(`${BASE_URL}/TPCW_best_sellers_servlet?subject=${encodeURIComponent(subject)}`);
      bestSellersLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'best sellers 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.31) {
    group('Product Detail', function () {
      const itemId = randomItemId();
      const res = http.get(`${BASE_URL}/TPCW_product_detail_servlet?I_ID=${itemId}`);
      productDetailLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'product detail 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.37) {
    group('Search', function () {
      const subject = randomSubject();
      const res = http.get(`${BASE_URL}/TPCW_search_request_servlet?search_type=subject&search_string=${encodeURIComponent(subject)}`);
      searchLatency.add(res.timings.duration);
      errorRate.add(isError(res.status));
      check(res, { 'search 200': (r) => r.status === 200 });
    });

  } else if (roll < 0.49) {
    group('Order Inquiry', function () {
      doOrderInquiry(uname, passwd);
    });

  } else if (roll < 0.69) {
    group('Shopping Cart', function () {
      buildCart();
    });

  } else if (roll < 0.87) {
    group('Buy Request', function () {
      const shoppingId = buildCart();
      if (shoppingId) {
        doBuyReq(shoppingId, uname, passwd);
      }
    });

  } else {
    group('Buy Confirm', function () {
      const shoppingId = buildCart();
      if (shoppingId) {
        const cId = doBuyReq(shoppingId, uname, passwd);
        if (cId) {
          doBuyConfirm(shoppingId, cId);
        }
      }
    });
  }

  thinkTime();
}
