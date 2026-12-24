#!/bin/bash
# Every Accessibility read/write in the add-ons must go through AXHelpers.swift, which gives
# each element a short messaging timeout. Exits 1 if any other add-on file calls AXUIElement*
# directly. That includes AXObserverAddNotification: registering sends a message to the target
# app and waits for its answer, so it must go through AX.observe, which adopts the element.
cd "$(dirname "$0")/.." || exit 2
pattern='AXUIElement(CopyAttributeValue|CopyAttributeValues|SetAttributeValue|PerformAction|CreateApplication|CopyElementAtPosition|CopyParameterizedAttributeValue)|AXObserverAddNotification'
bad=$(grep -nE "$pattern" Sources/Perch/AddOns/*.swift | grep -v '^Sources/Perch/AddOns/AXHelpers.swift:')
if [ -n "$bad" ]; then
  echo "Accessibility calls outside AXHelpers.swift:"
  echo "$bad"
  exit 1
fi
echo "ok: all Accessibility calls go through AXHelpers.swift"
