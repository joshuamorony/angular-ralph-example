import { formatDurationMsAsHHMMSS } from './duration-format';

describe('formatDurationMsAsHHMMSS', () => {
  it('formats 0 as 00:00:00', () => {
    expect(formatDurationMsAsHHMMSS(0)).toBe('00:00:00');
  });

  it('formats 1_000 as 00:00:01', () => {
    expect(formatDurationMsAsHHMMSS(1_000)).toBe('00:00:01');
  });

  it('formats 59_000 as 00:00:59', () => {
    expect(formatDurationMsAsHHMMSS(59_000)).toBe('00:00:59');
  });

  it('formats 60_000 as 00:01:00', () => {
    expect(formatDurationMsAsHHMMSS(60_000)).toBe('00:01:00');
  });

  it('formats 61_000 as 00:01:01', () => {
    expect(formatDurationMsAsHHMMSS(61_000)).toBe('00:01:01');
  });

  it('formats 3_600_000 as 01:00:00', () => {
    expect(formatDurationMsAsHHMMSS(3_600_000)).toBe('01:00:00');
  });

  it('formats 3_661_000 as 01:01:01', () => {
    expect(formatDurationMsAsHHMMSS(3_661_000)).toBe('01:01:01');
  });

  it('formats 36_000_000 (10h) as 10:00:00', () => {
    expect(formatDurationMsAsHHMMSS(36_000_000)).toBe('10:00:00');
  });

  it('truncates sub-second remainders instead of rounding', () => {
    expect(formatDurationMsAsHHMMSS(1_999)).toBe('00:00:01');
  });
});
