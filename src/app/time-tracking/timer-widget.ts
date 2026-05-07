import {
  Component,
  ChangeDetectionStrategy,
  signal,
  computed,
  inject,
  DestroyRef,
} from '@angular/core';
import { TimeEntriesService } from './time-entries';
import { formatDurationMsAsHHMMSS } from './duration-format';

@Component({
  selector: 'app-timer-widget',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <span>{{ display() }}</span>
    <button type="button" (click)="toggle()">
      @if (isRunning()) { Stop } @else { Start }
    </button>
  `,
})
export class TimerWidget {
  private readonly entriesService = inject(TimeEntriesService);
  private readonly destroyRef = inject(DestroyRef);

  private readonly startedAt = signal<number | null>(null);
  private readonly nowTick = signal(0);
  private intervalId: ReturnType<typeof setInterval> | null = null;

  readonly isRunning = computed(() => this.startedAt() !== null);
  private readonly elapsedMs = computed(() =>
    this.isRunning() ? this.nowTick() - this.startedAt()! : 0,
  );
  readonly display = computed(() => formatDurationMsAsHHMMSS(this.elapsedMs()));

  constructor() {
    this.destroyRef.onDestroy(() => this.clearInterval());
  }

  toggle(): void {
    if (this.isRunning()) {
      this.stop();
    } else {
      this.start();
    }
  }

  private start(): void {
    const now = Date.now();
    this.startedAt.set(now);
    this.nowTick.set(now);
    this.intervalId = setInterval(() => this.nowTick.set(Date.now()), 1000);
  }

  private stop(): void {
    const endedAt = Date.now();
    const started = this.startedAt()!;
    this.clearInterval();
    this.startedAt.set(null);
    this.entriesService.addEntry({
      durationMs: endedAt - started,
      startedAt: started,
      endedAt,
    });
  }

  private clearInterval(): void {
    if (this.intervalId !== null) {
      clearInterval(this.intervalId);
      this.intervalId = null;
    }
  }
}
