import { ComponentFixture, TestBed } from '@angular/core/testing';
import { TimerWidget } from './timer-widget';
import { TimeEntriesService } from './time-entries';

describe('TimerWidget', () => {
  let fixture: ComponentFixture<TimerWidget>;
  let service: TimeEntriesService;
  let nativeElement: HTMLElement;

  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-05-07T10:00:00Z'));

    TestBed.configureTestingModule({
      imports: [TimerWidget],
    });

    fixture = TestBed.createComponent(TimerWidget);
    service = TestBed.inject(TimeEntriesService);
    nativeElement = fixture.nativeElement;
    fixture.detectChanges();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  function getButton(): HTMLButtonElement {
    return nativeElement.querySelector('button')!;
  }

  function getDisplayText(): string {
    return nativeElement.textContent!.trim();
  }

  it('renders initial display of 00:00:00 and a Start button', () => {
    expect(getDisplayText()).toContain('00:00:00');
    const button = getButton();
    expect(button).toBeTruthy();
    expect(button.textContent!.trim()).toBe('Start');
  });

  it('changes button label to Stop after clicking Start', () => {
    getButton().click();
    fixture.detectChanges();

    expect(getButton().textContent!.trim()).toBe('Stop');
  });

  it('advances display after ticking', () => {
    getButton().click();
    fixture.detectChanges();

    vi.advanceTimersByTime(1_500);
    fixture.detectChanges();

    expect(getDisplayText()).toContain('00:00:01');

    vi.advanceTimersByTime(1_000);
    fixture.detectChanges();

    expect(getDisplayText()).toContain('00:00:02');
  });

  it('adds an entry to the service on Stop with correct fields', () => {
    const startTime = Date.now();

    getButton().click();
    fixture.detectChanges();

    vi.advanceTimersByTime(3_000);
    fixture.detectChanges();

    getButton().click();
    fixture.detectChanges();

    const entries = service.entries();
    expect(entries.length).toBe(1);
    expect(entries[0].durationMs).toBe(3_000);
    expect(entries[0].startedAt).toBe(startTime);
    expect(entries[0].endedAt).toBe(startTime + 3_000);
  });

  it('resets display to 00:00:00 and button to Start after Stop', () => {
    getButton().click();
    fixture.detectChanges();

    vi.advanceTimersByTime(3_000);
    fixture.detectChanges();

    getButton().click();
    fixture.detectChanges();

    expect(getDisplayText()).toContain('00:00:00');
    expect(getButton().textContent!.trim()).toBe('Start');
  });

  it('produces two entries after two Start/Stop cycles', () => {
    getButton().click();
    fixture.detectChanges();
    vi.advanceTimersByTime(2_000);
    getButton().click();
    fixture.detectChanges();

    getButton().click();
    fixture.detectChanges();
    vi.advanceTimersByTime(3_000);
    getButton().click();
    fixture.detectChanges();

    expect(service.entries().length).toBe(2);
  });

  it('clears interval on destroy so no further ticks occur', () => {
    const baselineTimerCount = vi.getTimerCount();

    getButton().click();
    fixture.detectChanges();

    expect(vi.getTimerCount()).toBeGreaterThan(baselineTimerCount);

    fixture.destroy();

    expect(vi.getTimerCount()).toBe(baselineTimerCount);
  });
});
