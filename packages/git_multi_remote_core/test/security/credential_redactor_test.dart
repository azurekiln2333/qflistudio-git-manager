import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:test/test.dart';

void main() {
  group('CredentialRedactor', () {
    test('masks injected secret values everywhere', () {
      final redactor = CredentialRedactor(<String>['s3cr3t-token']);
      final output = redactor.redact('fatal: auth s3cr3t-token rejected');
      expect(output, contains(CredentialRedactor.mask));
      expect(output, isNot(contains('s3cr3t-token')));
    });

    test('masks credentials embedded in URLs', () {
      final redactor = CredentialRedactor();
      expect(
        redactor.redact('https://user:pass@github.com/org/repo.git'),
        'https://***@github.com/org/repo.git',
      );
      expect(
        redactor.redact('https://ghp_abc123@github.com/org/repo.git'),
        'https://***@github.com/org/repo.git',
      );
      expect(
        redactor.redact('ssh://git@github.com/org/repo.git'),
        'ssh://***@github.com/org/repo.git',
      );
    });

    test('masks key/value secrets', () {
      final redactor = CredentialRedactor();
      expect(redactor.redact('password=hunter2'), 'password=***');
      expect(redactor.redact('token: abc123'), 'token: ***');
      expect(redactor.redact('API_KEY = "abc"'), contains('***'));
    });

    test('addSecret extends masking', () {
      final redactor = CredentialRedactor();
      redactor.addSecret('late-secret');
      expect(redactor.redact('value late-secret here'), contains('***'));
    });

    test('addSecrets ignores empty values', () {
      final redactor = CredentialRedactor(<String>['', 'abc']);
      redactor.addSecrets(<String>['', 'def']);
      expect(redactor.redact('abc def'), '*** ***');
    });

    test('redactAll maps every line', () {
      final redactor = CredentialRedactor(<String>['zzz']);
      expect(redactor.redactAll(<String>['a zzz', 'b']), <String>['a ***', 'b']);
    });

    test('redactDynamic masks sensitive keys recursively', () {
      final redactor = CredentialRedactor(<String>['topsecret']);
      final result = redactor.redactDynamic(<String, Object?>{
        'password': 'plain',
        'nested': <String, Object?>{'apiToken': 'x', 'note': 'topsecret'},
        'list': <Object?>['topsecret'],
      });
      final map = result! as Map<String, Object?>;
      expect(map['password'], CredentialRedactor.mask);
      final nested = map['nested']! as Map<String, Object?>;
      expect(nested['apiToken'], CredentialRedactor.mask);
      expect(nested['note'], CredentialRedactor.mask);
      expect((map['list']! as List<Object?>).first, CredentialRedactor.mask);
    });

    test('empty input is returned unchanged', () {
      expect(CredentialRedactor().redact(''), '');
    });
  });

  group('credentialHostFromUrl', () {
    test('extracts host from https URL', () {
      expect(
        credentialHostFromUrl('https://gitee.com/example/repo.git'),
        'gitee.com',
      );
    });

    test('extracts host from scp-like remote', () {
      expect(
        credentialHostFromUrl('git@github.com:org/repo.git'),
        'github.com',
      );
    });

    test('falls back to raw value for unknown shapes', () {
      expect(credentialHostFromUrl('not a url'), 'not a url');
    });
  });

  group('Manifest credential bearing URL helpers', () {
    test('urlContainsCredentials detects user info', () {
      expect(
        MultiRemoteConfigStore.urlContainsCredentials(
          'https://user:pass@github.com/org/repo.git',
        ),
        isTrue,
      );
      expect(
        MultiRemoteConfigStore.urlContainsCredentials('https://user@github.com/org/repo.git'),
        isTrue,
      );
      expect(
        MultiRemoteConfigStore.urlContainsCredentials('https://github.com/org/repo.git'),
        isFalse,
      );
      expect(
        MultiRemoteConfigStore.urlContainsCredentials('git@github.com:org/repo.git'),
        isFalse,
      );
    });

    test('redactUrl preserves scheme and host', () {
      expect(
        MultiRemoteConfigStore.redactUrl('https://user:tok@example.com/repo.git'),
        'https://***@example.com/repo.git',
      );
      expect(
        MultiRemoteConfigStore.redactUrl('https://example.com/repo.git'),
        'https://example.com/repo.git',
      );
    });
  });
}
