import { ComponentFixture, TestBed } from '@angular/core/testing';
import { EntriesList } from './entries-list';
import { TimeEntriesService } from './time-entries';

describe('EntriesList', () => {
  let fixture: ComponentFixture<EntriesList>;
  let service: TimeEntriesService;
  let nativeElement: HTMLElement;

  beforeEach(() => {
    TestBed.configureTestingModule({
      imports: [EntriesList],
    });

    service = TestBed.inject(TimeEntriesService);
    fixture = TestBed.createComponent(EntriesList);
    nativeElement = fixture.nativeElement;
    fixture.detectChanges();
  });

  it('renders empty-state message and no list items when there are no entries', () => {
    expect(nativeElement.textContent).toContain('No time entries yet');
    expect(nativeElement.querySelectorAll('li').length).toBe(0);
  });

  it('renders two entries newest-first with formatted durations after seeding two entries', () => {
    service.addEntry({ durationMs: 61_000, startedAt: 1000, endedAt: 62_000 });
    service.addEntry({ durationMs: 3_661_000, startedAt: 100_000, endedAt: 3_761_000 });
    fixture.detectChanges();

    const items = nativeElement.querySelectorAll('li');
    expect(items.length).toBe(2);
    expect(items[0].textContent).toContain('01:01:01');
    expect(items[1].textContent).toContain('00:01:01');
  });

  it('each row has a delete button with an accessible name identifying the entry duration', () => {
    service.addEntry({ durationMs: 83_000, startedAt: 0, endedAt: 83_000 });
    fixture.detectChanges();

    const deleteButton = nativeElement.querySelector('button');
    expect(deleteButton).toBeTruthy();
    expect(deleteButton!.getAttribute('aria-label')).toBe(
      'Delete entry of duration 00:01:23',
    );
  });

  it('clicking delete removes only that entry from the service and from the rendered list', () => {
    service.addEntry({ durationMs: 61_000, startedAt: 1000, endedAt: 62_000 });
    service.addEntry({ durationMs: 3_661_000, startedAt: 100_000, endedAt: 3_761_000 });
    fixture.detectChanges();

    const deleteButtons = nativeElement.querySelectorAll('button');
    expect(deleteButtons.length).toBe(2);

    deleteButtons[0].click();
    fixture.detectChanges();

    expect(service.entries().length).toBe(1);
    expect(service.entries()[0].durationMs).toBe(61_000);

    const remainingItems = nativeElement.querySelectorAll('li');
    expect(remainingItems.length).toBe(1);
    expect(remainingItems[0].textContent).toContain('00:01:01');
  });
});
