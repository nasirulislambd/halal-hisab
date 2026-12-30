/// A loan's days are kept at midday, so the day stays the same whatever the hour.
DateTime loanDay(DateTime d) => DateTime(d.year, d.month, d.day, 12);
