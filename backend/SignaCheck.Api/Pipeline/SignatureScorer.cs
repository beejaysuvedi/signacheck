using OpenCvSharp;

namespace SignaCheck.Api.Pipeline;

/// The seven sub-scores the overall similarity is built from. All are
/// 0..100 and all are computed from ink only — blank paper contributes
/// nothing anywhere, so a matching background can never lift the result.
public sealed record SubScores(
    double Shape,
    double Aspect,
    double Slant,
    double Size,
    double Spacing,
    double Components,
    double Stroke);

public sealed record ScoreResult(
    double Similarity,
    SubScores SubScores,
    double ChamferDistance,
    double Hausdorff90,
    double AlignmentDegrees,
    double AlignmentDx,
    double AlignmentDy,
    double ShapeConfidence);

/// Step 5 — calibrated similarity. Shape (skeleton chamfer distance after
/// a small rotation/translation search) dominates; the remaining terms
/// describe proportions and rhythm, never blank area. The cap
/// `overall = min(base, shape + slack)` guarantees that no combination of
/// weak-but-agreeing secondary terms can rescue a pair whose stroke shape
/// does not match, which is exactly the failure mode that made different
/// signatures score ~75% before.
///
/// Weights and thresholds were calibrated on the labelled fixture set
/// exported from Flutter (`backend/SignaCheck.Tests/Fixtures`, the same
/// images the BEFORE table used) — see CalibrationTests.
/// </summary>
public sealed class SignatureScorer
{
    // --- weights (sum = 1.0) ------------------------------------------
    // Calibrated on the 26 labelled fixture pairs: chosen to maximise the
    // gap between the worst genuine pair and the best different pair.
    // Shape stays dominant (and the cap below enforces it outright);
    // spacing and aspect carry the most information once rotation and
    // pen thickness are factored out, while frame-share (size) is the
    // weakest signal — it mostly reflects how the photo was framed — so
    // it gets the smallest share.
    public const double ShapeWeight = 0.48;
    public const double SpacingWeight = 0.17;
    public const double AspectWeight = 0.15;
    public const double StrokeWeight = 0.07;
    public const double SizeWeight = 0.05;
    public const double ComponentsWeight = 0.04;
    public const double SlantWeight = 0.04;

    /// Chamfer distance (canvas px) that maps to shape score ~50% when
    /// the signature is rendered at [ReferenceRenderWidth]. The score
    /// divides the measured chamfer by the pair's rendered width first,
    /// so ShapeTau keeps its meaning at any render scale: the fit may
    /// render one shape wide and another by height, and a relative
    /// shape difference of the same size still maps to the same score.
    public const double ShapeTau = 14.0;

    /// Rendered width (canvas px) ShapeTau is expressed against. The
    /// fit renders each pair at its own width, so this is only the
    /// yardstick: a pair rendered this wide needs a 14 px chamfer to
    /// read as shape ~50. Calibrated on the labelled fixture set
    /// (Fixtures.cs) so the relative chamfer separates the classes —
    /// every genuine pair above MatchThreshold, every different pair
    /// below it, with at least a 5-point gap.
    public const double ReferenceRenderWidth =
        0.735 * NormalizedSignature.CanvasWidth;

    /// How far above the shape score the overall may be lifted by the
    /// secondary terms. Keeps "agreeing but differently shaped" pairs low.
    public const double ShapeSlack = 15.0;

    // --- alignment search ---------------------------------------------
    private static readonly double[] CoarseRotations =
        { -10, -8, -6, -4, -2, 0, 2, 4, 6, 8, 10 };
    private static readonly int[] CoarseTranslations = { -4, 0, 4 };

    public ScoreResult Score(NormalizedSignature a, NormalizedSignature b)
    {
        Alignment align = AlignSkeletons(a.Skeleton, b.Skeleton);

        // Spacing is compared *after* alignment: where the strokes sit
        // must be measured in a shared frame, or a rotated capture would
        // score as a different writing rhythm.
        using Mat alignedCanvasB = Warp(b.Canvas, align.Degrees, align.Dx, align.Dy);

        double shape = ShapeScore(
            align.Chamfer, InkWidth(a.Canvas), InkWidth(b.Canvas));
        double aspect = SubScoreAspect(IntrinsicAspect(a.Canvas), IntrinsicAspect(b.Canvas));
        double slant = SubScoreSlant(
            a.Quality.SlantDegrees,
            b.Quality.SlantDegrees - align.Degrees);
        double size = SubSizeMode(a, b);
        double spacing = SubScoreSpacing(a.Canvas, alignedCanvasB);
        double components = SubScoreComponents(a.ComponentCount, b.ComponentCount);
        double stroke = SubScoreStroke(a.StrokeWidthRelative, b.StrokeWidthRelative);

        var subs = new SubScores(shape, aspect, slant, size, spacing, components, stroke);

        double baseScore =
            ShapeWeight * shape +
            SpacingWeight * spacing +
            AspectWeight * aspect +
            SizeWeight * size +
            StrokeWeight * stroke +
            ComponentsWeight * components +
            SlantWeight * slant;

        double overall = Math.Min(baseScore, shape + ShapeSlack);
        overall = Math.Clamp(overall, 0, 100);

        return new ScoreResult(
            Math.Round(overall, 1),
            subs,
            Math.Round(align.Chamfer, 2),
            Math.Round(align.P90, 2),
            Math.Round(align.Degrees, 2),
            Math.Round(align.Dx, 1),
            Math.Round(align.Dy, 1),
            Math.Round(shape, 1));
    }

    private sealed record Alignment(
        double Chamfer, double Degrees, double Dx, double Dy, double P90);

    // -------------------------------------------------------------------------
    // Shape: skeleton chamfer after a small rotation/translation search
    // -------------------------------------------------------------------------

    /// The chamfer is measured in canvas pixels, so its absolute size
    /// is the size of the render it was measured on. Normalising by the
    /// pair's rendered width first makes the score scale-free: the same
    /// relative shape difference scores the same whether the fit
    /// rendered the pair at 300 px or 500 px wide (ShapeTau then reads
    /// as 14 px at the [ReferenceRenderWidth] calibration render).
    private static double ShapeScore(
        double chamfer, double renderedWidthA, double renderedWidthB)
    {
        double rendered = Math.Max(
            1.0, (renderedWidthA + renderedWidthB) / 2.0);
        double tau = ShapeTau * rendered / ReferenceRenderWidth;
        return 100.0 * Math.Exp(-chamfer / tau);
    }

    /// Width (px) of the ink on a canvas — the scale the chamfer of
    /// this side was measured in.
    private static double InkWidth(Mat canvas)
    {
        canvas.GetArray(out byte[] pixels);
        int cols = canvas.Cols;
        int min = cols;
        int max = -1;
        for (int i = 0; i < pixels.Length; i++)
        {
            if (pixels[i] == 0)
            {
                continue;
            }

            int x = i % cols;
            if (x < min)
            {
                min = x;
            }

            if (x > max)
            {
                max = x;
            }
        }

        return max >= min ? max - min + 1 : 1;
    }

    /// Two-stage search: a coarse sweep over rotation/translation, then a
    /// one-step refinement around the winner. Both skeletons live on the
    /// shared canvas, so the search range only has to absorb the residual
    /// capture tilt and centring error.
    private static Alignment AlignSkeletons(Mat skeletonA, Mat skeletonB)
    {
        skeletonA.GetArray(out byte[] aPixels);
        var aPoints = new List<int>(4096);
        for (int i = 0; i < aPixels.Length; i++)
        {
            if (aPixels[i] != 0)
            {
                aPoints.Add(i);
            }
        }

        using Mat distanceA = DistanceMap(skeletonA);
        float[] dtA = ReadFloats(distanceA);

        double bestChamfer = double.MaxValue;
        double bestDegrees = 0;
        int bestDx = 0;
        int bestDy = 0;

        foreach (double degrees in CoarseRotations)
        {
            foreach (int dx in CoarseTranslations)
            {
                foreach (int dy in CoarseTranslations)
                {
                    double chamfer = ChamferAt(
                        skeletonB, aPoints, dtA, degrees, dx, dy);
                    if (chamfer < bestChamfer)
                    {
                        bestChamfer = chamfer;
                        bestDegrees = degrees;
                        bestDx = dx;
                        bestDy = dy;
                    }
                }
            }
        }

        // Refine around the coarse winner. The window is computed from
        // the *coarse* values and must not be re-read from the updated
        // best*: otherwise an improving candidate widens its own window
        // and the search walks away (it once aligned a pair by 17°/42 px,
        // i.e. over-fitting unrelated signatures onto each other).
        double coarseDegrees = bestDegrees;
        int coarseDx = bestDx;
        int coarseDy = bestDy;
        for (double degrees = coarseDegrees - 2;
             degrees <= coarseDegrees + 2;
             degrees += 1)
        {
            for (int dx = coarseDx - 1; dx <= coarseDx + 1; dx++)
            {
                for (int dy = coarseDy - 1; dy <= coarseDy + 1; dy++)
                {
                    double chamfer = ChamferAt(
                        skeletonB, aPoints, dtA, degrees, dx, dy);
                    if (chamfer < bestChamfer)
                    {
                        bestChamfer = chamfer;
                        bestDegrees = degrees;
                        bestDx = dx;
                        bestDy = dy;
                    }
                }
            }
        }

        if (bestChamfer == double.MaxValue)
        {
            bestChamfer = ShapeTau * 3; // one side had no skeleton at all
            return new Alignment(bestChamfer, 0, 0, 0, bestChamfer);
        }

        // Re-evaluate the winner to also get the partial Hausdorff distance
        // (90th percentile of the same point-to-shape distances): the mean
        // is what the score uses, the tail is reported as a cross-check.
        MeanAndPercentile(
            skeletonB, aPoints, dtA, bestDegrees, bestDx, bestDy,
            out _, out double p90);

        return new Alignment(bestChamfer, bestDegrees, bestDx, bestDy, p90);
    }

    /// Symmetric mean and 90th-percentile chamfer between A's skeleton
    /// and B's skeleton after transforming B by (degrees, dx, dy).
    private static void MeanAndPercentile(
        Mat skeletonB, List<int> aPoints, float[] dtA,
        double degrees, int dx, int dy,
        out double mean, out double p90)
    {
        mean = double.MaxValue;
        p90 = double.MaxValue;
        if (aPoints.Count == 0)
        {
            return;
        }

        using Mat warped = Warp(skeletonB, degrees, dx, dy);
        warped.GetArray(out byte[] bPixels);

        List<int> bPoints = new(4096);
        for (int i = 0; i < bPixels.Length; i++)
        {
            if (bPixels[i] != 0)
            {
                bPoints.Add(i);
            }
        }

        if (bPoints.Count == 0)
        {
            return;
        }

        using Mat distanceB = DistanceMap(warped);
        float[] dtB = ReadFloats(distanceB);

        var distances = new List<double>(aPoints.Count + bPoints.Count);
        foreach (int index in aPoints)
        {
            distances.Add(dtB[index]);
        }

        foreach (int index in bPoints)
        {
            distances.Add(dtA[index]);
        }

        distances.Sort();
        double sum = 0;
        foreach (double distance in distances)
        {
            sum += distance;
        }

        mean = sum / distances.Count;
        p90 = distances[(int)((distances.Count - 1) * 0.90)];
    }

    /// Symmetric mean chamfer distance between A's skeleton and B's
    /// skeleton after transforming B by (degrees, dx, dy).
    private static double ChamferAt(
        Mat skeletonB, List<int> aPoints, float[] dtA,
        double degrees, int dx, int dy)
    {
        if (aPoints.Count == 0)
        {
            return double.MaxValue;
        }

        using Mat warped = Warp(skeletonB, degrees, dx, dy);
        warped.GetArray(out byte[] bPixels);

        List<int> bPoints = new(4096);
        for (int i = 0; i < bPixels.Length; i++)
        {
            if (bPixels[i] != 0)
            {
                bPoints.Add(i);
            }
        }

        if (bPoints.Count == 0)
        {
            return double.MaxValue;
        }

        using Mat distanceB = DistanceMap(warped);
        float[] dtB = ReadFloats(distanceB);

        double sumAB = 0;
        foreach (int index in aPoints)
        {
            sumAB += dtB[index];
        }

        double sumBA = 0;
        foreach (int index in bPoints)
        {
            sumBA += dtA[index];
        }

        return (sumAB / aPoints.Count + sumBA / bPoints.Count) / 2.0;
    }

    /// Distance (px) from every pixel to the nearest ink pixel of [mask].
    /// distanceTransform measures distance to the nearest *zero* pixel, so
    /// the mask is inverted first — otherwise every background pixel would
    /// read 0 and the chamfer between two different skeletons would collapse.
    private static Mat DistanceMap(Mat mask)
    {
        using var inverted = new Mat();
        Cv2.BitwiseNot(mask, inverted);
        var distance = new Mat();
        Cv2.DistanceTransform(
            inverted, distance, DistanceTypes.L2, DistanceTransformMasks.Mask3);
        return distance;
    }

    private static float[] ReadFloats(Mat mat)
    {
        mat.GetArray(out float[] values);
        return values;
    }

    /// Rotation about the canvas centre plus a small translation, nearest
    /// neighbour so the one-pixel skeleton stays one pixel thick.
    private static Mat Warp(Mat mask, double degrees, double dx, double dy)
    {
        double radians = degrees * Math.PI / 180.0;
        double alpha = Math.Cos(radians);
        double beta = Math.Sin(radians);
        double cx = mask.Cols / 2.0;
        double cy = mask.Rows / 2.0;

        var matrix = new Mat(2, 3, MatType.CV_64FC1);
        matrix.SetArray(new[]
        {
            alpha, beta, (1 - alpha) * cx - beta * cy + dx,
            -beta, alpha, beta * cx + (1 - alpha) * cy + dy,
        });

        var output = new Mat();
        Cv2.WarpAffine(
            mask, output, matrix, mask.Size(),
            InterpolationFlags.Nearest, BorderTypes.Constant, Scalar.All(0));
        matrix.Dispose();
        return output;
    }

    // -------------------------------------------------------------------------
    // Secondary terms
    // -------------------------------------------------------------------------

    private static double SubScoreAspect(double aspectA, double aspectB)
    {
        if (aspectA <= 0 || aspectB <= 0)
        {
            return 0;
        }

        double ratio = Math.Abs(Math.Log(aspectA / aspectB));
        return 100.0 * Math.Exp(-ratio / 0.45);
    }

    /// Intrinsic proportion of the ink: sqrt of the eigenvalue ratio of
    /// the spatial covariance of the ink pixels. Eigenvalues are
    /// rotation-invariant, so a tilted capture keeps its proportions, and
    /// (unlike a bounding box) a thicker pen barely moves the number —
    /// the spread of a signature comes from where its strokes go, not
    /// from how wide the pen is.
    public static double IntrinsicAspect(Mat canvas)
    {
        canvas.GetArray(out byte[] pixels);
        int cols = canvas.Cols;

        double sumX = 0;
        double sumY = 0;
        int count = 0;
        for (int i = 0; i < pixels.Length; i++)
        {
            if (pixels[i] == 0)
            {
                continue;
            }

            sumX += i % cols;
            sumY += i / cols;
            count++;
        }

        if (count < 8)
        {
            return 0;
        }

        double meanX = sumX / count;
        double meanY = sumY / count;

        double mu20 = 0;
        double mu02 = 0;
        double mu11 = 0;
        for (int i = 0; i < pixels.Length; i++)
        {
            if (pixels[i] == 0)
            {
                continue;
            }

            double dx = (i % cols) - meanX;
            double dy = (i / cols) - meanY;
            mu20 += dx * dx;
            mu02 += dy * dy;
            mu11 += dx * dy;
        }

        mu20 /= count;
        mu02 /= count;
        mu11 /= count;

        double trace = mu20 + mu02;
        double delta = Math.Sqrt(Math.Max(
            0,
            (mu20 - mu02) * (mu20 - mu02) / 4.0 + mu11 * mu11));
        double lambdaMajor = trace / 2 + delta;
        double lambdaMinor = trace / 2 - delta;

        if (lambdaMinor <= 0.0001 || lambdaMajor <= 0)
        {
            return 0;
        }

        return Math.Sqrt(lambdaMajor / lambdaMinor);
    }

    private static double SubScoreSlant(double slantA, double slantB)
    {
        double difference = Math.Abs(slantA - slantB);
        return 100.0 * Math.Exp(-difference / 14.0);
    }

    /// How much of the frame the signature occupies (height and width
    /// share), which survives capture-distance differences between two
    /// photos of the same signature but not between two writers.
    private static double SubSizeMode(NormalizedSignature a, NormalizedSignature b)
    {
        double score = 100.0;
        score = Math.Min(score, ShareScore(
            a.Quality.InkHeight / (double)Math.Max(1, a.Quality.ImageHeight),
            b.Quality.InkHeight / (double)Math.Max(1, b.Quality.ImageHeight)));
        score = Math.Min(score, ShareScore(
            a.Quality.InkWidth / (double)Math.Max(1, a.Quality.ImageWidth),
            b.Quality.InkWidth / (double)Math.Max(1, b.Quality.ImageWidth)));
        return score;

        static double ShareScore(double shareA, double shareB)
        {
            if (shareA <= 0 || shareB <= 0)
            {
                return 0;
            }

            return 100.0 * Math.Exp(-Math.Abs(Math.Log(shareA / shareB)) / 0.6);
        }
    }

    /// Column and row ink profiles of the shared canvas: where the strokes
    /// sit horizontally (word rhythm) and vertically (baseline/descender
    /// placement). Pearson correlation, clipped at 0 — profiles that do
    /// not correlate simply earn nothing, they are never penalised below
    /// zero and never rewarded for sharing empty columns.
    private static double SubScoreSpacing(Mat canvasA, Mat canvasB)
    {
        canvasA.GetArray(out byte[] a);
        canvasB.GetArray(out byte[] b);
        int rows = canvasA.Rows;
        int cols = canvasA.Cols;

        var colsA = new double[cols];
        var colsB = new double[cols];
        var rowsA = new double[rows];
        var rowsB = new double[rows];

        for (int y = 0; y < rows; y++)
        {
            int offset = y * cols;
            for (int x = 0; x < cols; x++)
            {
                if (a[offset + x] != 0)
                {
                    colsA[x]++;
                    rowsA[y]++;
                }

                if (b[offset + x] != 0)
                {
                    colsB[x]++;
                    rowsB[y]++;
                }
            }
        }

        double columnCorrelation = Pearson(colsA, colsB);
        double rowCorrelation = Pearson(rowsA, rowsB);
        double correlation = (columnCorrelation + rowCorrelation) / 2.0;
        return 100.0 * Math.Clamp(correlation, 0, 1);
    }

    private static double Pearson(double[] x, double[] y)
    {
        double sumX = 0;
        double sumY = 0;
        for (int i = 0; i < x.Length; i++)
        {
            sumX += x[i];
            sumY += y[i];
        }

        double meanX = sumX / x.Length;
        double meanY = sumY / y.Length;

        double covariance = 0;
        double varianceX = 0;
        double varianceY = 0;
        for (int i = 0; i < x.Length; i++)
        {
            double dx = x[i] - meanX;
            double dy = y[i] - meanY;
            covariance += dx * dy;
            varianceX += dx * dx;
            varianceY += dy * dy;
        }

        if (varianceX <= 0 || varianceY <= 0)
        {
            return 0;
        }

        return covariance / Math.Sqrt(varianceX * varianceY);
    }

    private static double SubScoreComponents(int countA, int countB)
    {
        int larger = Math.Max(countA, countB);
        double tolerance = Math.Max(2, 0.45 * larger);
        double difference = Math.Abs(countA - countB);
        return 100.0 * Math.Exp(-difference / tolerance);
    }

    private static double SubScoreStroke(double relativeA, double relativeB)
    {
        if (relativeA <= 0 || relativeB <= 0)
        {
            return 0;
        }

        double ratio = Math.Abs(Math.Log(relativeA / relativeB));
        return 100.0 * Math.Exp(-ratio / 0.9);
    }
}
