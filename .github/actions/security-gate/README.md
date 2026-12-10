# 🚧 security-gate

Provides a single check to require, whatever the shape of the pipeline. It
reads the result of every job that precedes it, distinguishes a job that was
rightly skipped from one that was not, and passes only when everything that
had to run has succeeded. Deploys follow it, so nothing is released past a
failed check. Its log and the run's summary page show every job at a glance,
under the title `SECURITY GATE · <component>`. See [Security gate](../../../README.md#-security-gate).
[job.security-gate.yaml](../../workflows/README.md#-jobsecurity-gateyaml) wraps it as the last job of
a pipeline, which is the simpler way to use it.

> ⚠️ Fails when the gate's job doesn't list `detect-changes` in its
> `needs:`. List every check there too, and leave the deploys out.

> ⚠️ Run the gate's job with `if: always()`. Without it, a failed or skipped
> check skips the gate, and a skipped required check does not block a pull
> request.

```yaml
- uses: 8bit-industries/actions/.github/actions/security-gate@main
  with:
    # Required. The name of the pipeline without its emoji, as shown in
    # the gate's title.
    name: domain
    # Required. The results of the jobs the gate needs, as JSON. Always
    # exactly this expression.
    needs: ${{ toJSON(needs) }}
    # Required. The output of the detect-changes job.
    detected: ${{ needs.detect-changes.outputs.detected }}
```

No configuration file.
