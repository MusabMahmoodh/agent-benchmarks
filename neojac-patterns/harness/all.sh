#!/bin/bash
# In pp-box, detached: every group, then the marker.
export PP_NEOJAC="0.6.6 65c0e3b8ad9b"; rm -f /pp/logs/ALL-DONE
for g in ${GROUPS_TO_RUN:-core growth find serve reply copies release}; do python3 /pp/harness/matrix.py $g ${REPS:-3} >> /pp/logs/matrix.log 2>&1; done
echo "ALL-DONE $(date -u)" | tee /pp/logs/ALL-DONE >> /pp/logs/matrix.log
