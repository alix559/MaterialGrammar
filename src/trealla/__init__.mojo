"""Mojo wrapper package for Trealla Prolog via C FFI & String/JSON Bridge."""

from .engine import QueryIter, TreallaEngine
from .envelope import Envelope, escape_prolog_string, parse_envelope
