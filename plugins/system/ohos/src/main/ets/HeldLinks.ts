/** Offers each link to the app, and holds those that come before it takes any or that it does not take. */
export class HeldLinks {
  private readonly offer: (link: string, refused: () => void) => void;
  private held: string[] = [];
  private taken = false;

  constructor(offer: (link: string, refused: () => void) => void) {
    this.offer = offer;
  }

  take(): string[] {
    this.taken = true;
    return this.held.splice(0);
  }

  deliver(link: string): void {
    if (this.taken) {
      this.offer(link, () => this.held.push(link));
    } else {
      this.held.push(link);
    }
  }
}
