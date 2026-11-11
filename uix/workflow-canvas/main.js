// ShellUI module: adds a "Workflow Canvas" command and opens the canvas dashboard.
// UIX v2 (V5 appdef) — every shellFrame call goes over postMessage, so await them all.

function OnNewShellUI(shellUI) {
  shellUI.Events.Register(MFiles.Event.NewShellFrame, (shellFrame) => {
    // The shell frame isn't usable until Started fires.
    shellFrame.Events.Register(MFiles.Event.Started, () => {
      Start(shellFrame);
    });
  });
}

async function Start(shellFrame) {
  const openCanvasCmd = await shellFrame.Commands.CreateCustomCommand('Workflow Canvas');

  await shellFrame.Commands.AddCustomCommandToMenu(
    openCanvasCmd,
    MFiles.MenuLocation.MenuLocation_TopPaneMenu,
    1
  );
  // Creating/adding a command doesn't show it — it has to be activated explicitly.
  await shellFrame.Commands.SetCommandState(
    openCanvasCmd,
    MFiles.CommandLocation.MainMenu,
    MFiles.CommandState.CommandState_Active
  );

  shellFrame.Commands.Events.Register(MFiles.Event.CustomCommand, async (command) => {
    if (command !== openCanvasCmd) return;

    // A popup gives the canvas a full-size window; the right-pane tab is too narrow to draw in.
    // `workflow: null` opens it empty. Once an LLM step exists, its spec goes here
    // (CustomData must be structured-cloneable: plain JSON, no functions).
    await shellFrame.ShowPopupDashboard('WorkflowCanvas', { workflow: null }, 'Workflow Canvas');
  });
}
