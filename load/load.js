// Teste de carga em degraus.
// Uso: k6 run -e APP=cpu|io|memory -e CAP=<req/s de um pod> load/load.js
// CAP é a vazão que um pod aguenta sozinho (veja scripts/calibrate.sh).
// Cada nível é um múltiplo de CAP: "media" é o limite de um pod e "alta" passa do que um pod aguenta.
// A descida dura 6 min para dar tempo do HPA reduzir as réplicas (estabilização padrão de 5 min).
import http from 'k6/http';
import { check } from 'k6';

const APPS = {
  cpu:    { port: 30081, query: `?n=${__ENV.PARAM || 50000}` },
  io:     { port: 30082, query: `?mb=${__ENV.PARAM || 10}` },
  memory: { port: 30083, query: `?mb=${__ENV.PARAM || 200}` },
};

const app = APPS[__ENV.APP];
if (!app) {
  throw new Error('use -e APP=cpu, io ou memory');
}
const CAP = Number(__ENV.CAP);
if (!CAP) {
  throw new Error('use -e CAP=<req/s que um pod aguenta>');
}

const HOST = __ENV.HOST || '192.168.49.2';
const URL = `http://${HOST}:${app.port}/${app.query}`;

// [nome, múltiplo de CAP, duração em segundos]
// PRE=1: só o pré-aquecimento do VPA (carga moderada para o recommender acumular histórico)
const LEVELS = __ENV.PRE ? [['preaquecimento', 0.5, 240]] : [
  ['aquecimento', 0.1, 120],
  ['baixa',       0.3, 120],
  ['media',       1.0, 180],
  ['alta',        2.0, 180],
  ['descida',     0.1, 360],
];

// SCALE encurta as durações (ex.: -e SCALE=0.1 para um teste rápido)
const SCALE = Number(__ENV.SCALE || 1);

const scenarios = {};
let start = 0;
for (const [name, mult, fullSeconds] of LEVELS) {
  const seconds = Math.max(5, Math.round(fullSeconds * SCALE));
  scenarios[name] = {
    executor: 'constant-arrival-rate',
    // taxa fracionada: conta em janelas de 10 s
    rate: Math.max(1, Math.round(CAP * mult * 10)),
    timeUnit: '10s',
    duration: `${seconds}s`,
    startTime: `${start}s`,
    preAllocatedVUs: 50,
    maxVUs: 400,
  };
  start += seconds;
}

export const options = { scenarios };

export default function () {
  const res = http.get(URL, { timeout: '10s' });
  check(res, { 'status 200': (r) => r.status === 200 });
}
