---- MODULE Reuse ----
EXTENDS Naturals
VARIABLES rev, stored, key, delivered, checked
v == <<rev, stored, key, delivered, checked>>
Init == /\ rev = 1 /\ stored = 0 /\ key = 0 /\ delivered = 0 /\ checked = 0
Next == \/ /\ rev' = 3-rev /\ UNCHANGED <<stored,key,delivered,checked>>
        \/ \E i \in 1..2 : /\ stored'=rev /\ key'=i /\ UNCHANGED <<rev,delivered,checked>>
        \/ \E i \in 1..2 : /\ checked'=rev*10+i
                             /\ delivered'=(IF stored=rev /\ key=i THEN stored*10+key ELSE 0)
                             /\ UNCHANGED <<rev,stored,key>>
        \/ /\ checked'=0 /\ delivered'=0 /\ UNCHANGED <<stored,rev,key>>
Safe == delivered=0 \/ delivered=checked
====
