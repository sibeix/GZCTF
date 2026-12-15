using Microsoft.EntityFrameworkCore;

namespace GZCTF.Migrations;

/// <summary>
/// Upstream DatabaseHealthCheck requires an exact match between EF migration IDs and database
/// history. Keep fork-only columns out of that history so the official image can still start healthy.
/// The EF snapshot describes the full runtime model to keep future scaffolding incremental.
/// </summary>
internal static class MultiPortSchema
{
    // One PostgreSQL statement is atomic. Avoid taking table locks on normal restarts.
    // IF NOT EXISTS also handles a second application node starting at the same time.
    internal static Task ApplyAsync(AppDbContext context) => context.Database.ExecuteSqlRawAsync("""
        DO $$
        BEGIN
            IF EXISTS (
                SELECT 1 FROM (VALUES
                    ('"GameChallenges"'::regclass, 'AdditionalExposePorts'),
                    ('"ExerciseChallenges"'::regclass, 'AdditionalExposePorts'),
                    ('"Containers"'::regclass, 'AdditionalPorts'),
                    ('"Containers"'::regclass, 'AdditionalPublicPorts')
                ) AS expected(relation, column_name)
                WHERE NOT EXISTS (
                    SELECT 1 FROM pg_attribute
                    WHERE attrelid = expected.relation AND attname = expected.column_name AND NOT attisdropped
                )
            ) THEN
                ALTER TABLE "GameChallenges" ADD COLUMN IF NOT EXISTS "AdditionalExposePorts" integer[];
                ALTER TABLE "ExerciseChallenges" ADD COLUMN IF NOT EXISTS "AdditionalExposePorts" integer[];
                ALTER TABLE "Containers"
                    ADD COLUMN IF NOT EXISTS "AdditionalPorts" integer[],
                    ADD COLUMN IF NOT EXISTS "AdditionalPublicPorts" integer[];
            END IF;
        END $$;
        """);
}
