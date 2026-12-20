/// Pure Dart core for keeping one local Git repository in sync with several
/// remotes.
///
/// Zero Flutter imports. Desktop integration uses the official system `git`
/// executable through [DesktopGitCliBackend]; no libgit2 or mobile native Git
/// implementation is used here.
library;

export 'src/backend/desktop_git_cli_backend.dart'
    show DesktopGitCliBackend, defaultGitExecutableNames;
export 'src/backend/git_backend.dart'
    show
        GitBackend,
        GitCommandException,
        GitCommandRequest,
        GitCommandResult;
export 'src/backend/process_runner.dart'
    show
        ProcessRequest,
        ProcessResultData,
        ProcessRunner,
        SystemProcessRunner;
export 'src/config/multi_remote_config_store.dart'
    show
        ConfigSecurityException,
        MultiRemoteConfigStore,
        RepositoryConfigLoadResult;
export 'src/credentials/credential_vault.dart'
    show CredentialVault, GitCredential, credentialHostFromUrl;
export 'src/environment/git_environment.dart'
    show
        GitEnvironment,
        GitEnvironmentStatus,
        compareVersionStrings;
export 'src/installer/installer_manifest.dart'
    show
        ArchiveKind,
        InstallerAsset,
        InstallerManifestProvider,
        InstallerVerification,
        OfficialGitChannel;
export 'src/installer/official_git_installer.dart'
    show
        GitInstallResult,
        GitInstallStatus,
        HttpDownloadResponse,
        InstallerHttpClient,
        InstallerIntegrityException,
        InstallerProgress,
        IoInstallerHttpClient,
        OfficialGitInstaller;
export 'src/installer/official_git_manifest_provider.dart'
    show OfficialGitManifestProvider;
export 'src/models/branch_mapping.dart' show BranchMapping;
export 'src/models/remote_config.dart' show RemoteConfig;
export 'src/models/remote_operation_result.dart'
    show
        BranchAheadBehind,
        GitOperationType,
        RemoteOperationResult,
        RemoteOperationStatus,
        RemoteStatus;
export 'src/models/remote_policy.dart' show FetchPolicy, PushPolicy;
export 'src/models/repository_config.dart' show RemoteGroup, RepositoryConfig;
export 'src/orchestration/cancel_token.dart'
    show CancelToken, OperationCancelledException;
export 'src/orchestration/multi_remote_orchestrator.dart'
    show MultiRemoteOrchestrator;
export 'src/security/credential_redactor.dart' show CredentialRedactor;
