import unittest

from fortschritt import CROWD_MIN_OK, short, state


def vote(v, current=True, answered=True):
    return {'vote': v, 'current': current, 'answered': answered, 'device': 'x'}


class StateTest(unittest.TestCase):
    e = {'status': 'entwurf', 'rechnung_geprueft': True}

    def test_ohne_und_entwurf(self):
        self.assertEqual(state(None, []), 'ohne')
        self.assertEqual(state({'status': 'entwurf'}, []), 'entwurf')
        self.assertEqual(state(self.e, []), 'nachgerechnet')

    def test_meldung_geht_vor(self):
        votes = [vote('ok')] * CROWD_MIN_OK + [vote('falsch')]
        self.assertEqual(state(self.e, votes), 'gemeldet')

    def test_crowd_nur_aktuelle_fassung_und_nach_richtiger_antwort(self):
        self.assertEqual(state(self.e, [vote('ok')] * CROWD_MIN_OK), 'crowd')
        self.assertEqual(state(self.e, [vote('ok', current=False)] * CROWD_MIN_OK),
                         'nachgerechnet')
        self.assertEqual(state(self.e, [vote('ok', answered=False)] * CROWD_MIN_OK),
                         'nachgerechnet')
        # Meldung zu einer alten Fassung zählt nicht mehr
        self.assertEqual(state(self.e, [vote('falsch', current=False)]), 'nachgerechnet')

    def test_geprueft_schlaegt_alles(self):
        self.assertEqual(state({'status': 'geprueft'}, [vote('falsch')]), 'geprueft')

    def test_kurzform(self):
        self.assertEqual(short('2024_AC108'), 'AC108')


if __name__ == '__main__':
    unittest.main()
