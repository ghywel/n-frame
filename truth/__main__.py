import os
import sys

if __package__ in (None, ""):                         # run as a file (python3 -I truth/__main__.py): find the package
    sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    from truth.cli import main
else:
    from .cli import main

if __name__ == "__main__":
    sys.exit(main())
