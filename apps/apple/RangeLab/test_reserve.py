import unittest
from reserve import evaluate, grouped
from segments import model


class ReserveTests(unittest.TestCase):
    def test_header_and_delay(self):
        # First two units are headers. At t=5 there are 10 s of playable data.
        arrivals = [(2,2), (1,5), (1,20), (1,25)]
        deadlines = [0,0,0,10,20]
        self.assertEqual(evaluate(arrivals,deadlines,10,18,45),(5,10))
        self.assertEqual(evaluate(arrivals,deadlines,15,18,12),(12,10))

    def test_insufficient_trace(self):
        with self.assertRaises(ValueError):
            evaluate([(1,1)], [0,1,2,3], 1, 2, 10)

    def test_round_down(self):
        self.assertEqual(list(grouped([(1,1),(3,2),(8,4)],2)), [(8,2),(24,4)])

    def test_no_skipping_holes(self):
        for size in [1,2,4,8]:
            for rolling in [False, True]:
                for stream in [False, True]:
                    trace = list(model(size,2,rolling,stream,181))
                    self.assertEqual(len(trace),181)
                    self.assertEqual(trace,sorted(trace))


if __name__ == '__main__':
    unittest.main()
