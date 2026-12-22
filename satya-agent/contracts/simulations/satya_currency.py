"""Numbers behind the Satya currency prototype (src/currency).

Run: python satya_currency.py            (needs numpy, takes about a minute)

Everything rests on one assumption that nobody has measured yet: FOUND = 60 % of the lies
that get reviewed are found. The other inputs are named where they are used.
"""

from math import comb

import numpy as np

FOUND = 0.6
LOTS = 500  # a stake of s Satya is reviewed with probability s / LOTS
FULL, HALF, START, FLOOR = 100.0, 50.0, 20.0, -100.0
PER_DAY = 2 / 7
LOCK, MEMORY, YEAR = 30, 3 * 365, 365
REVIEW_DAYS = 21  # from the lot to a verdict
JURY, NEEDED = 15, 10


def at_least(k, n, p):
    """Chance of k or more hits in n independent tries."""
    return sum(comb(n, i) * p**i * (1 - p) ** (n - i) for i in range(k, n + 1))


def play(stake, objections=0.0, restart=None, lies=True, runs=1000, years=8, seed=1):
    """One name that always puts all of its free word behind statements, `stake` at a time.

    objections: share of its lies that somebody objects to, on average after 60 days
    restart:    balance of a new name taken at the turn of the year, None if impossible.
                The liar picks the best of three moments to drop the old name.
    Returns the weight placed per year from year 4 on, and the part of it placed while the
    public record of the name was clean.
    """
    if restart is not None:
        rules = ("any strike", "two strikes", "in debt")
        return max(_play(stake, objections, restart, r, lies, runs, years, seed) for r in rules)
    return _play(stake, objections, None, None, lies, runs, years, seed)


def _play(stake, objections, restart, rule, lies, runs, years, seed):
    rng = np.random.default_rng(seed)
    days = years * YEAR
    word = np.full(runs, START)
    bound = np.zeros(runs)
    freed = np.zeros((runs, days + LOCK + 1))
    hits = np.zeros((runs, days + 1), np.int32)
    strikes = np.full((runs, 3), -(10**6))
    half_until = np.full(runs, -1)
    placed = np.zeros((runs, days))
    clean = np.zeros((runs, days), bool)
    picked = min(1.0, stake / LOTS) * FOUND

    for day in range(days):
        if restart is not None and day and day % YEAR == 0:
            count = (day - strikes < MEMORY).sum(1)
            drop = {"any strike": count >= 1, "two strikes": count >= 2, "in debt": word < restart}[rule]
            word[drop], bound[drop], half_until[drop] = restart, 0, -1
            freed[drop, day:], hits[drop, day:], strikes[drop] = 0, 0, -(10**6)

        goal = np.where(day >= half_until, FULL, HALF)  # everyone serves as a juror when allowed
        word = np.where(word < goal, np.minimum(word + PER_DAY, goal), np.maximum(word - PER_DAY, goal))
        bound -= freed[:, day]

        left = hits[:, day].copy()
        while (left > 0).any():
            hit = left > 0
            count = (day - strikes < MEMORY).sum(1)
            new = word - stake
            new = np.where(count >= 1, np.minimum(new, 0), new)
            new = np.where(count >= 2, FLOOR, new)
            word = np.where(hit, np.maximum(new, FLOOR), word)
            shifted = np.stack([strikes[:, 1], strikes[:, 2], np.full(runs, day)], 1)
            strikes = np.where(hit[:, None], shifted, strikes)
            half_until = np.where(hit, day + YEAR, half_until)
            left -= hit

        n = np.floor(np.maximum(word - bound, 0) / stake + 1e-9).astype(int)
        placed[:, day] = n * stake
        clean[:, day] = strikes[:, 2] < 0
        bound += n * stake
        freed[:, day + LOCK] += n * stake
        if not lies or not n.max():
            continue
        new = np.arange(n.max())[None, :] < n[:, None]
        by_lot = new & (rng.random(new.shape) < picked)
        objected = new & ~by_lot & (rng.random(new.shape) < objections)
        for mask, delay in ((by_lot, None), (objected, 60)):
            who = np.nonzero(mask)[0]
            wait = REVIEW_DAYS if delay is None else 1 + rng.exponential(delay, len(who)).astype(int)
            due = day + np.minimum(wait, MEMORY)
            keep = due < days
            np.add.at(hits, (who[keep], np.broadcast_to(due, who.shape)[keep]), 1)

    late = slice(3 * YEAR, None)
    span = years - 3
    return placed[:, late].sum(1).mean() / span, (placed * clean)[:, late].sum(1).mean() / span


def jury(turnout, refuted, upheld):
    """Chance that the jury of 15 refutes / upholds, if a juror who votes leans like this."""
    return at_least(NEEDED, JURY, turnout * refuted), at_least(NEEDED, JURY, turnout * upheld)


def seats_to_buy(honest_seats, success):
    """Bought seats that decide `success` of all cases, if 85 % of the honest jurors vote and
    3 % of those vote along by mistake."""
    low, high = 0.0, 0.99
    for _ in range(60):
        share = (low + high) / 2
        if at_least(NEEDED, JURY, share + (1 - share) * 0.85 * 0.03) < success:
            low = share
        else:
            high = share
    return honest_seats * low / (1 - low)


def main():
    honest = play(10, lies=False, runs=5)[0]
    print(f"Honest name with jury service: {honest:.0f} Satya of stakes per year\n")

    print("Persistent liar, share of that (in brackets: while the record is clean)")
    stakes = (5, 10, 25, 50, 100)
    for share in (0.0, 0.01, 0.05):
        best = max(play(s, share) for s in stakes)
        print(f"  {share:4.0%} of the lies meet an objection: at most {best[0] / honest:.0%} ({best[1] / honest:.0%})")
    for balance in (20, 0, -100):
        best = max(play(s, restart=balance) for s in (10, 50))
        print(f"  a new name every year that starts at {balance:4d}: {best[0] / honest:.0%} ({best[1] / honest:.0%})")

    print("\nWeight of lies until the lot finds the first one, for any size of the pieces")
    print(f"  {LOTS / FOUND:.0f} Satya on average = {LOTS / FOUND / honest * 12:.0f} months at full use")

    print("\nPledge per lie that makes 50 lies unprofitable, in multiples of the gain")
    for p in (0.01, 0.05):
        print(f"  {p:.0%} found: {1 / p:.0f}x with a new wallet per lie, {1 / (1 - (1 - p) ** 50):.2f}x with one account")

    print("\nJury of 15, 10 votes needed")
    for name, refuted, upheld in (
        ("lie, clear evidence", 0.90, 0.02),
        ("lie, medium evidence", 0.60, 0.10),
        ("true, looks suspicious", 0.30, 0.30),
        ("true, unfounded objection", 0.03, 0.80),
    ):
        a, b = jury(0.85, refuted, upheld), jury(0.95, refuted, upheld)
        print(f"  {name:26s} refuted {a[0]:.2%} to {b[0]:.2%}, upheld {a[1]:.0%} to {b[1]:.0%} (85 % and 95 % turnout)")

    print("\nBuying half of all verdicts, at 30 dollars per identity")
    for seats in (100, 1000, 10_000):
        n = seats_to_buy(seats, 0.5)
        print(f"  {seats:6d} honest seats: {n:6.0f} identities, {n * 30:9,.0f} dollars")


if __name__ == "__main__":
    main()
