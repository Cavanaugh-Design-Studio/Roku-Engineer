using System;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Threading;
using System.Windows.Forms;

// Small Windows GUI host: WPF stays native, and no console or npm install is
// needed to open the launch center. All setup actions remain in reviewed source.
internal static class RokuEngineerLauncher
{
    [STAThread]
    private static void Main(string[] args)
    {
        try
        {
            if (args.Length < 1) throw new ArgumentException("Pass the Roku Engineer checkout directory.");
            string root = Path.GetFullPath(args[0]);
            string script = Path.Combine(root, "scripts", "launcher", "Roku-Engineer-Launcher.ps1");
            if (!File.Exists(script)) throw new FileNotFoundException("Launcher source is missing from this checkout.");
            using (Runspace runspace = RunspaceFactory.CreateRunspace(InitialSessionState.CreateDefault()))
            {
                runspace.ApartmentState = ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();
                using (PowerShell powershell = PowerShell.Create())
                {
                    powershell.Runspace = runspace;
                    powershell.AddCommand(script).AddParameter("Root", root);
                    if (args.Length > 1) powershell.AddParameter("StateDirectory", Path.GetFullPath(args[1]));
                    powershell.Invoke();
                    if (powershell.InvocationStateInfo.State == PSInvocationState.Failed)
                    {
                        MessageBox.Show(powershell.InvocationStateInfo.Reason.Message,
                            "Roku Engineer Launch Center", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    }
                }
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Roku Engineer Launch Center", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
