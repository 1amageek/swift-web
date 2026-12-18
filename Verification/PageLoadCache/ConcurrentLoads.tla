---- MODULE ConcurrentLoads ----
EXTENDS Naturals, Sequences, FiniteSets
VARIABLES owners, queue, wait, done, version, snapshots
vars == <<owners, queue, wait, done, version, snapshots>>
Keys == 1..3
RangeOf(q) == {q[i] : i \in DOMAIN q}
Init == /\ owners = {} /\ queue = <<>> /\ wait = {} /\ done = {}
        /\ version = 1 /\ snapshots = [k \in Keys |-> 0]
Touch(k) == LET rest == SelectSeq(queue, LAMBDA x: x # k)
            IN Append(IF Len(rest) = 2 THEN Tail(rest) ELSE rest,k)
Next ==
  \/ /\ version' = 3 - version /\ UNCHANGED <<owners,queue,wait,done,snapshots>>
  \/ \E k \in Keys:
    \/ /\ k \notin owners /\ owners' = owners \cup {k}
       /\ snapshots' = [snapshots EXCEPT ![k] = version]
       /\ UNCHANGED <<queue,wait,done,version>>
    \/ /\ k \in owners /\ k \notin done /\ wait' = wait \cup {k}
       /\ UNCHANGED <<owners,queue,done,version,snapshots>>
    \/ /\ k \in wait /\ wait' = wait \ {k} /\ done' = done \cup {k}
       /\ UNCHANGED <<owners,queue,version,snapshots>>
    \/ /\ k \in owners /\ owners' = owners \ {k}
       /\ wait' = wait \ {k} /\ done' = done \cup (wait \cap {k})
       /\ queue' \in {queue,Touch(k)} /\ UNCHANGED <<version,snapshots>>
    \/ /\ k \in RangeOf(queue) /\ k \notin owners /\ snapshots[k] = version
       /\ queue' = Touch(k) /\ UNCHANGED <<owners,wait,done,version,snapshots>>
Safe == /\ wait \subseteq owners /\ wait \cap done = {}
        /\ Len(queue) <= 2 /\ Cardinality(RangeOf(queue)) = Len(queue)
====
