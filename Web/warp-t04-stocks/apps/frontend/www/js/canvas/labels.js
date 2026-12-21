const LABELS = {
  en: {
    documentTitle: 'Stocks',
    today: 'Today',
    daysAgo: (days) => `${days}d ago`,
    horizon: (days) => `${days}d`,
    average: 'avg',
    volume: 'vol',
    open: 'O',
    high: 'H',
    low: 'L',
    volumeShort: 'V',
    mid: 'mid',
    last: 'last',
    block: 'BLOCK',
  },
  ko: {
    documentTitle: '주식',
    today: '오늘',
    daysAgo: (days) => `${days}일 전`,
    horizon: (days) => `${days}일`,
    average: '평균',
    volume: '거래량',
    open: '시',
    high: '고',
    low: '저',
    volumeShort: '량',
    mid: '중간',
    last: '현재',
    block: '대량',
  },
};

export function normalizeLanguage(raw) {
  return raw === 'ko' ? 'ko' : 'en';
}

export function labelsFor(language) {
  return LABELS[normalizeLanguage(language)];
}
