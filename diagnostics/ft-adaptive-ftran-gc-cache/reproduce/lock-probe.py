"""Only an ownership check for Windows watchdog, never an LP launch."""
from pathlib import Path
import fcntl,sys
with (Path(__file__).resolve().parents[1]/'results/suite.lock').open('r') as h:
 try:fcntl.flock(h,fcntl.LOCK_EX|fcntl.LOCK_NB)
 except BlockingIOError:sys.exit(75)
sys.exit(0)
