# Rules and checked questions

A lesson has two ways to assess a student. It can watch: rules over a probe's
reading raise a warning inside the simulation step, and the warning waits for
the student to acknowledge it. And it can ask: the lesson's steps carry
questions, and the session remembers how many attempts each one has had. On
this page a beaker of water sits on a hot plate. A lamp shows the rules, and
two questions wait in the panel.

## Step 1: Write the rules

A `.f3d.rule` file holds the rules one lab runs. A condition is written in
the expression language, and its units are checked when the file is read, so
you find a typo when the file opens, not when the water gets hot. The
clearing condition is a little lower than the trip, so a reading sitting
right on 40 °C doesn't flicker the warning on and off.

{{code rules}}

## Step 2: The loop the lesson runs in

A sampler turns the beaker's state into a reading, and a probe on an entity
gives that reading a name. The rules read the probe by that name. The hot
plate's reading comes in as input each step, so a replay heats the same
water at the same steps.

{{code loop}}

## Step 3: Install the rules

`RuleBook.install` runs the rules in the step's publish phase. Every change of
state is an event on the step channel (`f3d.rule.tripped`,
`f3d.rule.cleared`, `f3d.rule.acknowledged`), so a replay trips the same rules
at the same steps. The worst rule shown on the probe's entity is published
there as a `RuleIndicator`.

{{code install}}

## Step 4: Heat the water

The page is its own hot plate. It heats towards a temperature set by the
power, three times faster than in life, and feeds the reading in.

{{code heat}}

## Step 5: Show the indicator

The indicator carries the severity's colour while a rule is up, black when
it is normal, and a flash that drops to a half once someone acknowledges it.
A level can map the same numbers onto a material with a scene binding.

{{code lamp}}

## Step 6: Acknowledge it

An acknowledgement is input, not a call on the rule book. It is recorded on
the tape and moves the rule in the step that takes it. Acknowledged, the
warning stays up while the water is hot and goes back to normal once it
cools.

{{code acknowledge}}

## Step 7: Ask the questions

A lesson level's `edu_step` entities carry their questions under `check`:
the question, the answers accepted, and how many attempts the student gets
before an accepted answer is shown.

{{code questions}}

The session belongs to the lesson, not to the step on screen. A student who
steps back to a question finds their attempts still spent. Every answer goes
to whoever listens, and a gradebook's wire is one of those listeners.

{{code session}}

## Step 8: What the page checks

On a loop of its own, 45 °C raises the warning in the step that reads it,
with the lamp flashing, and an acknowledgement fed two steps later moves it
on. A wrong answer spends an attempt, and the right one settles the question
whatever its case and spacing.

{{code check}}

> **Tip.** `flutter3d_education_lti` sends an answer to a learning platform's
> gradebook: `session.onAnswer((a) => unawaited(reporter.recordAttempt(a)))`.
