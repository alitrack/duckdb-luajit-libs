-- parity probes for privacy — 确定性 op（mask_cn/dateshift）；
-- 刻意排除 dp_*/laplace（随机噪声，两臂本就该不同——parity 只对拍确定性契约）
return {
  { op = 'mask_cn', v = '11010519491231002X', kind = 'idcard', mode = 'star' },
  { op = 'mask_cn', v = '11010519491231002X', kind = 'idcard', mode = 'hash', salt = 'k1' },
  { op = 'mask_cn', v = '13812345678', mode = 'star' },
  { op = 'mask_cn', v = 'not-an-id', kind = 'auto', mode = 'star' },
  { op = 'dateshift', v = '2026-03-04', key = '10001', salt = '', days = 180, with_delta = true },
  { op = 'dateshift', v = '2024-02-29', key = 'x', days = 30 },
  { op = 'dateoffset', v = '-', key = '10001', days = 180 },
  { op = 'redact_text', v = 'call 13812345678 or mail zhangsan@x.com', dict = { 'zhangsan' } },
}
