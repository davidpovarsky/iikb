# Niv compact keyboard acceptance

Independent iOS host app and XCUITest probe for the iPad suggestions-only experiment. Generate the harness project with XcodeGen, install and enable the Niv extension on a dedicated iPad simulator, then run the NivCompactProbe tests. The external text-entry scenario uses XCTest synthetic input, not a connected physical keyboard. A real iPad hardware-keyboard test remains necessary. This harness is not part of the shipping app.
